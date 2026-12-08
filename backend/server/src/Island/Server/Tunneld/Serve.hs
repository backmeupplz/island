module Island.Server.Tunneld.Serve
  ( Settings (..)
  , runTunneld
  , ask
  , receiveFrame
  , watchEvents
  ) where

import Control.Concurrent (forkIO)
import Control.Concurrent.Async (race_)
import Control.Concurrent.MVar (newMVar, readMVar)
import Control.Concurrent.STM (atomically, dupTChan, modifyTVar', newBroadcastTChanIO, newTVarIO, readTChan)
import Control.Exception (IOException, SomeException, bracket, finally, try)
import Control.Monad (forever, unless, void, when)
import Crypto.Hash (Digest, SHA256, hash)
import Data.ByteString qualified as ByteString
import Data.ByteString.Lazy qualified as Lazy
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.Foldable (traverse_)
import Data.Maybe (isJust)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32)
import GHC.Clock (getMonotonicTime)
import Island.Server.Env (Journal (..))
import Island.Server.Tunneld.Control (applying, choosing, stateOf, stopping)
import Island.Server.Tunneld.Crypto
import Island.Server.Tunneld.Daemon
import Island.Server.Tunneld.Device (Caller (..), Device (..), deviceCreate, devicePublic, deviceSign)
import Island.Server.Tunneld.Interface (handshakesOf)
import Island.Server.Tunneld.Logbook (Entry (..), newLogbook, readLog, record, wantedBy)
import Island.Server.Tunneld.Message
import Island.Server.NetworkEvents (onInterfaceEvents)
import Island.Server.Tunneld.Monitor (announce, currentState, monitor, watchdog)
import Island.Server.Tunneld.Wake (onResume)
import Island.Server.Tunneld.Secrets (secretDelete, secretRead, secretWrite)
import Network.Socket
import Network.Socket.ByteString (recv)
import Network.Socket.ByteString.Lazy (sendAll)
import System.Directory (findExecutable, removePathForcibly)
import System.Posix.Files (setFileMode, setOwnerAndGroup)
import System.Posix.User (getGroupEntryForName, groupID)

runTunneld :: Journal -> Settings -> IO ()
runTunneld journal settings = do
  pkcheck <- maybe (findExecutable "pkcheck") (pure . Just) settings.pkcheck
  when (null pkcheck) (journal.write "pkcheck is not on this machine: lock keys cannot sign until polkit is installed")
  resolver <- findExecutable "resolvectl"
  when (null resolver) (journal.write "resolvectl is not on this machine: DNS stays with the network")
  logbook <- newLogbook settings.state journal
  daemon <-
    Daemon settings journal
      <$> newMVar Nothing
      <*> (getMonotonicTime >>= newIORef)
      <*> newKems
      <*> pure Device{directory = settings.state, pkcheck}
      <*> pure logbook
      <*> pure resolver
      <*> newIORef Nothing
      <*> newIORef Map.empty
      <*> newIORef 0
      <*> newIORef (0, fromIntegral lookEvery)
      <*> newIORef Nothing
      <*> newBroadcastTChanIO
      <*> newTVarIO 0
      <*> newIORef Nothing
      <*> newIORef Map.empty
      <*> newTVarIO False
  void (forkIO (watchdog daemon))
  void (forkIO (monitor daemon))
  remembered <- ifNameToIndex (T.unpack settings.interface) >>= newIORef . fmap fromIntegral
  void (forkIO (onInterfaceEvents journal (changed daemon remembered)))
  void (forkIO (onResume journal (woke daemon "the machine woke from sleep")))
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
        case decodeRequest (Lazy.fromStrict body) of
          Right Watch -> watching daemon caller connection
          decoded -> do
            reply <- case decoded of
              Left problem -> pure (Failed BadRequest problem)
              Right request -> either (\(failure :: SomeException) -> Failed TunnelProblem (T.pack (show failure))) id <$> try (answer daemon caller request)
            when (either (const False) changesState decoded) (announce daemon)
            sendAll connection (frame (encodeReply reply))
            loop caller
  changesState = \case
    Apply _ _ -> True
    Down -> True
    SetWanted _ -> True
    _ -> False

-- | The app's watching connection: the tunnel's state at once, then every event for this user or for all, until the
-- app closes it.
watching :: Daemon -> Caller -> Socket -> IO ()
watching daemon caller connection = do
  events <- atomically (modifyTVar' daemon.watchers (+ 1) >> dupTChan daemon.pushed)
  state <- currentState daemon
  owner <- fmap (.owner) <$> readMVar daemon.applied
  known <- if owner == Just caller.uid then Map.toList <$> readIORef daemon.handshook else pure []
  let send = sendAll connection . frame
      pushing = forever do
        (to, event) <- atomically (readTChan events)
        when (all (== caller.uid) to) (send (encodePushed event))
      closed = recv connection 4096 >>= \received -> unless (ByteString.null received) closed
      opening = send (encodeReply Watching) >> traverse_ (send . encodePushed) (StateChanged state : fmap (uncurry LinkChanged) known)
  void (try @IOException (opening >> race_ closed pushing))
    `finally` (atomically (modifyTVar' daemon.watchers (subtract 1)) >> getMonotonicTime >>= writeIORef daemon.heard)

-- | A link or address changed: the monitor looks at once, and a failed start is tried again now. A change to the
-- tunnel's own interface is the helper's doing, not news of the network; any other wakes the app's chain.
changed :: Daemon -> IORef (Maybe Word32) -> [Word32] -> IO ()
changed daemon remembered indices = do
  current <- fmap fromIntegral <$> ifNameToIndex (T.unpack daemon.settings.interface)
  previous <- atomicModifyIORef' remembered \held -> (maybe held Just current, held)
  writeIORef daemon.retry (0, fromIntegral lookEvery)
  nudge daemon
  unless (all (\index -> Just index `elem` [current, previous]) indices) (woke daemon "the network changed")

woke :: Daemon -> T.Text -> IO ()
woke daemon why = do
  daemon.journal.write (why <> ": telling the app")
  push daemon Nothing Woke
  nudge daemon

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
  Apply text edge -> applying daemon caller text edge
  Down -> stopping daemon caller
  Wanted -> Choice <$> wantedBy daemon.settings.state caller.uid
  SetWanted on -> choosing daemon caller on
  State -> stateOf daemon
  Log category message failed -> Done <$ record daemon.logbook Entry{uid = caller.uid, origin = "app", category, failed, message}
  ReadLog -> Logged <$> readLog daemon.logbook caller.uid
  LastError -> Missed <$> readIORef daemon.failure
  Watch -> pure (Failed BadRequest "watch turns the connection into a stream of events")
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

-- | Opens a watching connection and hands over each event the helper pushes, until it closes the connection.
watchEvents :: FilePath -> (Lazy.ByteString -> IO ()) -> IO (Either T.Text ())
watchEvents path each =
  try @IOException
    ( bracket (Network.Socket.socket AF_UNIX Stream defaultProtocol) close \connection -> do
        connect connection (SockAddrUnix path)
        sendAll connection (frame (encodeRequest Watch))
        receiveFrame connection >>= \case
          Just reply | decodeReply (Lazy.fromStrict reply) == Right Watching -> do
            let go = receiveFrame connection >>= traverse_ (\event -> each (Lazy.fromStrict event) >> go)
            Right <$> go
          Just reply -> pure (Left (T.pack (show reply)))
          Nothing -> pure (Left "the helper closed the connection")
    )
    >>= \case
      Left failure -> pure (Left (T.pack (show failure)))
      Right outcome -> pure outcome
