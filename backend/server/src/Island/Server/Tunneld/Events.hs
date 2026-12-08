module Island.Server.Tunneld.Events
  ( listening
  , watching
  ) where

import Control.Applicative ((<|>))
import Control.Concurrent (forkIO)
import Control.Concurrent.Async (race_)
import Control.Concurrent.MVar (readMVar)
import Control.Concurrent.STM (atomically, dupTChan, modifyTVar', readTChan)
import Control.Exception (IOException, finally, try)
import Control.Monad (forever, unless, void, when)
import Data.ByteString qualified as ByteString
import Data.Foldable (traverse_)
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Word (Word32)
import GHC.Clock (getMonotonicTime)
import Island.Server.Env (Journal (..))
import Island.Server.NetworkEvents (onInterfaceEvents)
import Island.Server.Tunneld.Daemon
import Island.Server.Tunneld.Device (Caller (..))
import Island.Server.Tunneld.Message
import Island.Server.Tunneld.Monitor (currentState)
import Island.Server.Tunneld.Wake (onResume)
import Network.Socket (Socket, ifNameToIndex)
import Network.Socket.ByteString (recv)
import Network.Socket.ByteString.Lazy (sendAll)

watching :: Daemon -> Caller -> Socket -> IO ()
watching daemon caller connection = do
  events <- atomically (modifyTVar' daemon.pushing.watchers (+ 1) >> dupTChan daemon.pushing.pushed)
  state <- currentState daemon
  owner <- fmap (.owner) <$> readMVar daemon.applied
  known <- if owner == Just caller.uid then Map.toList <$> readIORef daemon.pushing.handshook else pure []
  let send = sendAll connection . frame
      relaying = forever do
        (to, event) <- atomically (readTChan events)
        when (all (== caller.uid) to) (send (encodePushed event))
      closed = recv connection 4096 >>= \received -> unless (ByteString.null received) closed
      opening = send (encodeReply Watching) >> traverse_ (send . encodePushed) (StateChanged state : fmap (uncurry LinkChanged) known)
  void (try @IOException (opening >> race_ closed relaying))
    `finally` (atomically (modifyTVar' daemon.pushing.watchers (subtract 1)) >> getMonotonicTime >>= writeIORef daemon.heard)

changed :: Daemon -> IORef (Maybe Word32) -> [Word32] -> IO ()
changed daemon remembered indices = do
  current <- fmap fromIntegral <$> ifNameToIndex (T.unpack daemon.settings.interface)
  previous <- atomicModifyIORef' remembered \held -> (current <|> held, held)
  writeIORef daemon.retry (0, fromIntegral lookEvery)
  nudge daemon
  unless (all (\index -> Just index `elem` [current, previous]) indices) (woke daemon "the network changed")

woke :: Daemon -> T.Text -> IO ()
woke daemon why = do
  daemon.journal.write (why <> ": telling the app")
  push daemon Nothing Woke
  nudge daemon

listening :: Daemon -> IO ()
listening daemon = do
  remembered <- ifNameToIndex (T.unpack daemon.settings.interface) >>= newIORef . fmap fromIntegral
  void (forkIO (onInterfaceEvents daemon.journal (changed daemon remembered)))
  void (forkIO (onResume daemon.journal (woke daemon "the machine woke from sleep")))
