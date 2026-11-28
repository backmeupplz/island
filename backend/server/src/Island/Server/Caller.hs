module Island.Server.Caller
  ( callerOf
  , standingOf
  , require
  , addressOf
  ) where

import Control.Concurrent.STM (readTVarIO)
import Data.ByteString.Char8 qualified as Char8
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Authority (Caller (..), Need, authorize)
import Island.Core.Keys (callHeader, callMatches)
import Island.Server.Config (Coordinator (..), Machine (..))
import Island.Server.Edge (Edge (..))
import Island.Server.Env (Clock (..))
import Island.Server.Messages (dottedAddress)
import Island.Server.Roster (approvedKeys, lockdown)
import Island.Server.Store (Store (..), Stored (..))
import Network.Socket (SockAddr (..))
import Peculiar.Rpc qualified as Rpc

callerOf :: Edge -> Rpc.Context -> IO Caller
callerOf = classifyCaller True

standingOf :: Edge -> Rpc.Context -> IO Caller
standingOf = classifyCaller False

classifyCaller :: Bool -> Edge -> Rpc.Context -> IO Caller
classifyCaller tagged edge context = case context.peer of
  Just (SockAddrUnix _) -> pure Local
  Just (SockAddrInet _ host) -> classify (dottedAddress host)
  _ -> pure Stranger
 where
  classify address
    | address == edge.config.hub.address = vouched Hub edge.hubBase
    | address `elem` fmap (.address) edge.config.machines = pure Fixed
    | otherwise = do
        everyone <- edge.store.everyone
        approved <- approvedKeys <$> readTVarIO edge.roster
        case filter (\stored -> stored.address == address) everyone of
          stored : _
            | not (lockdown edge.trust) || Set.member stored.publicKey approved -> vouched Approved (Just stored.edgeBase)
            | otherwise -> vouched Waiting (Just stored.edgeBase)
          [] -> pure Stranger
  vouched caller base = do
    now <- edge.clock.now
    pure if not tagged || any (authentic now) base then caller else Stranger
  authentic now base = case Char8.split '.' <$> Rpc.lookupHeader callHeader context.metadata of
    Just [stamp, tag]
      | Just (unix, "") <- Char8.readInteger stamp
      , abs (now - unix) <= 120 ->
          callMatches base context.requestPath unix tag
    _ -> False

require :: Edge -> Need -> Rpc.Context -> IO ()
require edge need context = do
  caller <- callerOf edge context
  either (const (Rpc.throwRpc Rpc.PermissionDenied "this call is for approved island members")) pure (authorize need caller)

addressOf :: Rpc.Context -> Maybe T.Text
addressOf context = case context.peer of
  Just (SockAddrInet _ host) -> Just (dottedAddress host)
  _ -> Nothing
