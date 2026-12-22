module Island.Server.Tunneld.Control
  ( applying
  , stopping
  , choosing
  , stateOf
  ) where

import Control.Concurrent.MVar (modifyMVar)
import Control.Monad (unless, when)
import Data.IORef (writeIORef)
import Data.Maybe (isJust, isNothing)
import Data.Text qualified as T
import Island.Core.EdgeFilter (EdgeRule (..), parseEdge)
import Island.Core.Links (changes, started)
import Island.Core.Quick (Quick (..), parseQuick)
import Island.Server.Tunneld.Daemon
import Island.Server.Tunneld.Device (Caller (..))
import Island.Server.Tunneld.Interface (applyQuick, describeApplyError, takeDown)
import Island.Server.Tunneld.Logbook (setWantedBy, wantedBy)
import Island.Server.Tunneld.Message (Problem (..), Reply (..))
import Island.Server.Tunneld.Monitor (currentState, forgetDns)
import Network.Socket (ifNameToIndex)

present :: Daemon -> IO Bool
present daemon = isJust <$> ifNameToIndex (T.unpack daemon.settings.interface)

stopping :: Daemon -> Caller -> IO Reply
stopping daemon caller = modifyMVar daemon.applied \held -> do
  up <- present daemon
  when (isJust held || up) (note daemon caller.uid "tunnel" False "stop: asked by the app")
  forgetDns daemon
  takeDown daemon.settings.interface >>= \case
    Left problem -> pure (Nothing, Failed TunnelProblem (describeApplyError problem))
    Right () -> pure (Nothing, Done)

choosing :: Daemon -> Caller -> Bool -> IO Reply
choosing daemon caller on = do
  before <- wantedBy daemon.settings.state caller.uid
  setWantedBy daemon.settings.state caller.uid on
  unless (before == on) (note daemon caller.uid "follow" False (if on then "turned on by the owner" else "turned off by the owner"))
  pure Done

stateOf :: Daemon -> IO Reply
stateOf daemon = Shown <$> currentState daemon

applying :: Daemon -> Caller -> T.Text -> Maybe T.Text -> IO Reply
applying daemon caller text edge = case (parseQuick text, maybe (Right Nothing) parseEdge edge) of
  (Left problem, _) -> pure (Failed TunnelProblem ("the configuration cannot be read: " <> T.pack (show problem)))
  (_, Left shown) -> pure (Failed TunnelProblem ("the edge's address " <> shown <> " is not an IPv4 address"))
  (_, Right Nothing) -> pure (Failed TunnelProblem "the tunnel does not start without the edge's address")
  (Right quick, Right rule) ->
    wantedBy daemon.settings.state caller.uid >>= \case
      False -> do
        note daemon caller.uid "follow" False "not starting the tunnel: the owner turned island off"
        pure (Started False)
      True -> modifyMVar daemon.applied \current -> do
        up <- present daemon
        let address = (.address) <$> rule
            new = Applied{text, quick, edge = rule, trimmed = False, owner = caller.uid}
        applyQuick daemon.settings.interface rule (if up then fmap (.quick) current else Nothing) quick >>= \case
          Left problem -> do
            note daemon caller.uid "tunnel" True ("applying failed: " <> describeApplyError problem)
            writeIORef daemon.failure (Just (describeApplyError problem))
            -- An exit turned off stays off: what brings a missing interface back is the configuration without it.
            left <- present daemon
            pure (if (up || isJust current) && isNothing quick.exit && not left then Just new else current, Failed TunnelProblem (describeApplyError problem))
          Right () -> do
            note daemon caller.uid "tunnel" False $ case current of
              Just old | up -> "applied in place: " <> changes old.quick quick address
              _ -> "started: " <> started quick address
            writeIORef daemon.retry (0, fromIntegral lookEvery)
            writeIORef daemon.failure Nothing
            -- The monitor sets the names, at once.
            nudge daemon
            pure (Just new, Started True)
