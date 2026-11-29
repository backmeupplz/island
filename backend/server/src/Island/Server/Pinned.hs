module Island.Server.Pinned
  ( Edgeward (..)
  , edgewardOf
  , withEdge
  ) where

import Control.Concurrent (forkIO)
import Control.Concurrent.Async (race_, withAsync)
import Control.Exception (SomeException, bracket, displayException, finally, throwIO, try)
import Control.Monad (forever, unless, void)
import Data.ByteString qualified as ByteString
import Data.ByteString.Lazy qualified as Lazy
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Text qualified as T
import Data.X509 (CertificateChain (..), encodeSignedObject)
import Network.Socket qualified as Socket
import Network.Socket.ByteString qualified as SocketBytes
import Network.TLS qualified as TLS
import Peculiar.Rpc qualified as Rpc
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)

data Edgeward
  = Clear
  | Unpinned
  | PinnedTo ByteString.ByteString

edgewardOf :: ByteString.ByteString -> Edgeward
edgewardOf certificate = if ByteString.null certificate then Clear else PinnedTo certificate

withEdge :: Edgeward -> T.Text -> Int -> (Rpc.Transport -> IO a) -> IO a
withEdge Clear host port use = Rpc.withNativeClient Rpc.Plaintext host port use
withEdge edgeward host port use = withSystemTempDirectory "island-edge" \directory -> do
  let path = directory </> "edge.sock"
  bracket (Socket.socket Socket.AF_UNIX Socket.Stream Socket.defaultProtocol) Socket.close \listener -> do
    Socket.bind listener (Socket.SockAddrUnix path)
    Socket.listen listener 4
    failure <- newIORef Nothing
    outcome <- try @SomeException $ withAsync (forever (accepted failure listener)) \_ ->
      Rpc.connect Rpc.defaultDialing (Rpc.Unix path) \connection -> use (Rpc.Http2 connection Rpc.Grpc)
    case outcome of
      Right result -> pure result
      Left problem -> readIORef failure >>= maybe (throwIO problem) (throwIO . userError . ("the edge was not reached over TLS: " <>))
 where
  accepted failure listener = do
    (local, _) <- Socket.accept listener
    void (forkIO ((try @SomeException (relay local) >>= either (writeIORef failure . Just . displayException) pure) `finally` Socket.close local))
  relay local = withTcp \remote -> do
    context <- TLS.contextNew remote (parameters edgeward)
    TLS.handshake context
    negotiated <- TLS.getNegotiatedProtocol context
    unless (negotiated == Just "h2") (throwIO (userError "the edge did not agree to HTTP/2"))
    race_ (upward local context) (downward local context) `finally` void (try @SomeException (TLS.bye context))
  withTcp continue = do
    resolved <- Socket.getAddrInfo (Just Socket.defaultHints{Socket.addrSocketType = Socket.Stream}) (Just (T.unpack host)) (Just (show port))
    case resolved of
      [] -> throwIO (userError "the edge's address does not resolve")
      address : _ -> bracket (Socket.openSocket address) Socket.close \remote -> Socket.connect remote (Socket.addrAddress address) >> continue remote
  upward local context = do
    bytes <- SocketBytes.recv local 16384
    unless (ByteString.null bytes) (TLS.sendData context (Lazy.fromStrict bytes) >> upward local context)
  downward local context = do
    bytes <- TLS.recvData context
    unless (ByteString.null bytes) (SocketBytes.sendAll local bytes >> downward local context)
  parameters security =
    (TLS.defaultParamsClient (T.unpack host) "")
      { TLS.clientSupported = TLS.defaultSupported{TLS.supportedVersions = [TLS.TLS13]}
      , TLS.clientHooks =
          TLS.defaultClientHooks
            { TLS.onServerCertificate = \_ _ _ chain -> [] <$ unless (presented security chain) (throwIO (userError "the edge's certificate is not the one the network descriptor pins"))
            , TLS.onSuggestALPN = pure (Just ["h2"])
            }
      }
  presented security (CertificateChain chain) = case (security, chain) of
    (PinnedTo pinned, leaf : _) -> encodeSignedObject leaf == pinned
    (PinnedTo _, []) -> False
    _ -> True
