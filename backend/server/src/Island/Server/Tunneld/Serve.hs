module Island.Server.Tunneld.Serve
  ( Settings (..)
  , runTunneld
  , ask
  , receiveFrame
  ) where

import Control.Concurrent (forkIO, threadDelay)
import Control.Concurrent.MVar (MVar, modifyMVar, newMVar, readMVar)
import Control.Exception (IOException, SomeException, bracket, finally, try)
import Control.Monad (forever, void, when)
import Crypto.Hash (Digest, SHA256, hash)
import Data.ByteString qualified as ByteString
import Data.ByteString.Lazy qualified as Lazy
import Data.Foldable (for_)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.Maybe (isJust)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Clock (getMonotonicTime)
import Island.Core.EdgeFilter (EdgeRule, parseEdge)
import Island.Core.Quick (Quick (..), keepPeers, parseQuick)
import Island.Server.Env (Journal (..))
import Island.Server.Tunneld.Crypto
import Island.Server.Tunneld.Device (Caller (..), Device (..), deviceCreate, devicePublic, deviceSign)
import Island.Server.Tunneld.Interface (applyQuick, describeApplyError, handshakesOf, takeDown)
import Island.Server.Tunneld.Message
import Island.Server.Tunneld.Secrets (secretDelete, secretRead, secretWrite)
import Network.Socket
import Network.Socket.ByteString (recv)
import Network.Socket.ByteString.Lazy (sendAll)
import System.Directory (findExecutable, removePathForcibly)
import System.Exit (ExitCode (..))
import System.Posix.Files (setFileMode, setOwnerAndGroup)
import System.Posix.User (getGroupEntryForName, groupID)
import System.Process (readProcessWithExitCode)

data Settings = Settings
  { socket :: FilePath
  , interface :: T.Text
  , state :: FilePath
  , pkcheck :: Maybe FilePath
  , group :: T.Text
  , forgetAfter :: Int
  }

data Applied = Applied
  { text :: T.Text
  , quick :: Quick
  , edge :: Maybe EdgeRule
  , trimmed :: Bool
  }

data Daemon = Daemon
  { settings :: Settings
  , journal :: Journal
  , applied :: MVar (Maybe Applied)
  , heard :: IORef Double
  , kems :: Kems
  , device :: Device
  }

runTunneld :: Journal -> Settings -> IO ()
runTunneld journal settings = do
  pkcheck <- maybe (findExecutable "pkcheck") (pure . Just) settings.pkcheck
  when (null pkcheck) (journal.write "pkcheck is not on this machine: lock keys cannot sign until polkit is installed")
  daemon <- Daemon settings journal <$> newMVar Nothing <*> (getMonotonicTime >>= newIORef) <*> newKems <*> pure Device{directory = settings.state, pkcheck}
  void (forkIO (watchdog daemon))
  removePathForcibly settings.socket
  bracket (Network.Socket.socket AF_UNIX Stream defaultProtocol) close \listener -> do
    bind listener (SockAddrUnix settings.socket)
    setFileMode settings.socket 0o660
    try @IOException (getGroupEntryForName (T.unpack settings.group)) >>= \case
      Right entry -> setOwnerAndGroup settings.socket (-1) (groupID entry)
      Left _ -> journal.write ("there is no group " <> settings.group <> ": only root can use the socket")
    listen listener 16
    journal.write ("serving " <> T.pack settings.socket)
    forever do
      (connection, _) <- accept listener
      void (forkIO (talk daemon connection `finally` close connection))

talk :: Daemon -> Socket -> IO ()
talk daemon connection = do
  (pid, uid, _) <- getPeerCredential connection
  case (pid, uid) of
    (Just process, Just user) -> loop Caller{pid = fromIntegral process, uid = fromIntegral user}
    _ -> pure ()
 where
  loop caller =
    receiveFrame connection >>= \case
      Nothing -> pure ()
      Just body -> do
        getMonotonicTime >>= writeIORef daemon.heard
        reply <- case decodeRequest (Lazy.fromStrict body) of
          Left problem -> pure (Failed BadRequest problem)
          Right request -> either (\(failure :: SomeException) -> Failed TunnelProblem (T.pack (show failure))) id <$> try (answer daemon caller request)
        sendAll connection (frame (encodeReply reply))
        loop caller

receiveFrame :: Socket -> IO (Maybe ByteString.ByteString)
receiveFrame connection =
  exactly 4 >>= \case
    Nothing -> pure Nothing
    Just header -> either (const (pure Nothing)) exactly (frameLength header)
 where
  exactly size = go size []
   where
    go 0 parts = pure (Just (ByteString.concat (reverse parts)))
    go left parts = do
      part <- recv connection (min left 65536)
      if ByteString.null part then pure Nothing else go (left - ByteString.length part) (part : parts)

digestOf :: T.Text -> T.Text
digestOf text = T.pack (show (hash (TE.encodeUtf8 text) :: Digest SHA256))

answer :: Daemon -> Caller -> Request -> IO Reply
answer daemon caller = \case
  Apply text edge -> applying daemon text edge
  Down -> modifyMVar daemon.applied \_ ->
    takeDown daemon.settings.interface >>= \case
      Left problem -> pure (Nothing, Failed TunnelProblem (describeApplyError problem))
      Right () -> pure (Nothing, Done)
  Running -> do
    current <- readMVar daemon.applied
    up <- ifNameToIndex (T.unpack daemon.settings.interface)
    pure $ Digest case current of
      Just each | not each.trimmed, isJust up -> Just (digestOf each.text)
      _ -> Nothing
  Handshakes -> Seen <$> handshakesOf daemon.settings.interface
  KeyPair -> madeKeyPair
  PublicKey private -> pure (publicOf private)
  Agree private peer -> pure (agreed private peer)
  KemKeyPair -> kemMade daemon.kems caller.uid
  KemEncapsulate public -> kemSealed public
  KemDecapsulate handle ciphertext -> kemOpened daemon.kems caller.uid handle ciphertext
  LockPublic -> devicePublic daemon.device caller.uid
  LockCreate -> deviceCreate daemon.device caller.uid
  LockSign message reason -> deviceSign daemon.device caller message reason
  LockVerify public message signature -> verified public message signature
  SeedsPublic seeds -> seedsPublic seeds
  SeedsSign seeds message -> seedsSigned seeds message
  SecretRead key -> secretRead daemon.settings.state caller.uid key
  SecretWrite key value -> secretWrite daemon.settings.state caller.uid key value
  SecretDelete key -> secretDelete daemon.settings.state caller.uid key

applying :: Daemon -> T.Text -> Maybe T.Text -> IO Reply
applying daemon text edge = case (parseQuick text, maybe (Right Nothing) parseEdge edge) of
  (Left problem, _) -> pure (Failed TunnelProblem ("the configuration cannot be read: " <> T.pack (show problem)))
  (_, Left shown) -> pure (Failed TunnelProblem ("the edge's address " <> shown <> " is not an IPv4 address"))
  (_, Right Nothing) -> pure (Failed TunnelProblem "the tunnel does not start without the edge's address")
  (Right quick, Right rule) -> modifyMVar daemon.applied \current ->
    applyQuick daemon.settings.interface rule quick >>= \case
      Left problem -> pure (current, Failed TunnelProblem (describeApplyError problem))
      Right () -> do
        resolving daemon quick
        pure (Just Applied{text, quick, edge = rule, trimmed = False}, Done)

resolving :: Daemon -> Quick -> IO ()
resolving daemon quick =
  findExecutable "resolvectl" >>= \case
    Nothing -> pure ()
    Just tool -> do
      let interface = T.unpack daemon.settings.interface
          steps = if null quick.dns then [["revert", interface]] else [["dns", interface] <> fmap T.unpack quick.dns, ["domain", interface, "~."], ["default-route", interface, "true"]]
      for_ steps \arguments ->
        try @IOException (readProcessWithExitCode tool arguments "") >>= \case
          Right (ExitFailure _, _, err) -> daemon.journal.write ("resolvectl " <> T.pack (unwords arguments) <> " failed: " <> T.strip (T.pack err))
          Left failure -> daemon.journal.write ("resolvectl could not run: " <> T.pack (show failure))
          Right (ExitSuccess, _, _) -> pure ()

watchdog :: Daemon -> IO ()
watchdog daemon = forever do
  threadDelay (min 60 daemon.settings.forgetAfter * 1_000_000)
  now <- getMonotonicTime
  last' <- readIORef daemon.heard
  when (now - last' > fromIntegral daemon.settings.forgetAfter) do
    modifyMVar daemon.applied \case
      Just current
        | not current.trimmed
        , length current.quick.peers > 2 -> do
            let alone = keepPeers 2 current.quick
            applyQuick daemon.settings.interface current.edge alone >>= \case
              Left problem -> daemon.journal.write ("the neighbours could not be dropped: " <> describeApplyError problem) >> pure (Just current, ())
              Right () -> daemon.journal.write "the app is silent: direct neighbours dropped" >> pure (Just current{quick = alone, trimmed = True}, ())
      other -> pure (other, ())

ask :: FilePath -> Lazy.ByteString -> IO (Either T.Text Lazy.ByteString)
ask path body =
  try @IOException
    ( bracket (Network.Socket.socket AF_UNIX Stream defaultProtocol) close \connection -> do
        connect connection (SockAddrUnix path)
        sendAll connection (frame body)
        receiveFrame connection
    )
    >>= \case
      Left failure -> pure (Left (T.pack (show failure)))
      Right Nothing -> pure (Left "the helper closed the connection")
      Right (Just reply) -> pure (Right (Lazy.fromStrict reply))
