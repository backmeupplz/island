module Island.Server.Caller
  ( callerOf
  , standingOf
  , require
  , addressOf
  , privileged
  , isLimited
  , limitedAddresses
  , limitedKeys
  , partnersOf
  , poolOf
  , takenBy
  , invitationAddress
  , freeSlots
  , replacedFor
  , logged
  , loggedStream
  ) where

import Control.Concurrent.STM (readTVarIO)
import Control.Exception (SomeException, catch, displayException, fromException, throwIO)
import Control.Monad (unless, when)
import Data.ByteString.Char8 qualified as Char8
import Data.Foldable (fold)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Address (Address, FixedError (..), Pool (..), fixedAt, parseAddress, renderAddress)
import Island.Core.Authority (Caller (..), Need, authorize)
import Island.Core.Invite (Invitation (..), Invitations, sweep)
import Island.Core.Keys (callHeader, callMatches)
import Island.Core.Mesh (partners)
import Island.Server.Config (Coordinator (..), Machine (..), Range (..))
import Island.Server.Edge (Edge (..))
import Island.Server.Env (Clock (..), Journal (..))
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

privileged :: Rpc.Context -> Bool
privileged context = case context.peer of
  Just (SockAddrInet port _) -> port < 1024
  _ -> False

limitedAddresses :: Edge -> Set.Set Address
limitedAddresses edge = Set.fromList (mapMaybe parseAddress (foldMap Map.elems edge.config.limited))

isLimited :: Edge -> T.Text -> Bool
isLimited edge text = any (`Set.member` limitedAddresses edge) (parseAddress text)

limitedKeys :: Edge -> [Stored] -> Set.Set T.Text
limitedKeys edge everyone = Set.fromList [stored.publicKey | stored <- everyone, isLimited edge stored.address]

partnersOf :: Edge -> [Stored] -> T.Text -> [Stored] -> [Stored]
partnersOf edge everyone me = partners edge.config.hub.publicKey (limitedKeys edge everyone) me (.publicKey)

poolOf :: Edge -> Maybe Pool
poolOf edge = Pool <$> parseAddress edge.config.pool.first <*> parseAddress edge.config.pool.last

takenBy :: Edge -> [Stored] -> Set.Set Address
takenBy edge everyone =
  Set.fromList
    ( mapMaybe
        parseAddress
        (edge.config.hub.address : edge.config.edge.address : fmap (.address) edge.config.machines <> fmap (.address) everyone)
    )

freeSlots :: Edge -> [Stored] -> [(T.Text, T.Text)]
freeSlots edge everyone =
  [ (name, renderAddress address)
  | pool <- foldMap pure (poolOf edge)
  , (name, text) <- foldMap Map.toList edge.config.limited
  , Just declared <- [parseAddress text]
  , Right address <- [fixedAt pool (takenBy edge everyone) declared]
  ]

logged :: Edge -> T.Text -> (Rpc.Context -> request -> IO response) -> Rpc.Context -> request -> IO response
logged edge name handler context request = do
  edge.journal.write (name <> " from " <> callerName context)
  handler context request `catch` \(failure :: SomeException) -> do
    edge.journal.write (name <> " from " <> callerName context <> " failed: " <> described failure)
    throwIO failure

described :: SomeException -> T.Text
described failure = case fromException failure of
  Just (refusal :: Rpc.RpcError) -> T.pack (show refusal.status.code) <> ": " <> refusal.status.message
  Nothing -> T.pack (displayException failure)

type Streaming request send = Rpc.Context -> request -> send -> IO ()

loggedStream :: Edge -> T.Text -> Streaming request send -> Streaming request send
loggedStream edge name handler context request send = logged edge name (\inner held -> handler inner held send) context request

callerName :: Rpc.Context -> T.Text
callerName context = fromMaybe "the edge itself" (addressOf context)

replacedFor :: T.Text -> Maybe T.Text -> Invitations -> Invitations
replacedFor slot fixed
  | T.null slot = id
  | otherwise = Map.filter (\held -> held.address /= fixed)

invitationAddress :: Edge -> Rpc.Context -> Integer -> T.Text -> T.Text -> IO (Maybe T.Text)
invitationAddress edge context now text slot = do
  caller <- callerOf edge context
  when (caller /= Local && any (isLimited edge) (addressOf context)) (Rpc.throwRpc Rpc.PermissionDenied "a limited member cannot invite devices")
  if
    | not (T.null slot) -> do
        unless (Map.member slot (fold edge.config.limited)) (Rpc.throwRpc Rpc.NotFound "no limited device has this name")
        everyone <- edge.store.everyone
        maybe (Rpc.throwRpc Rpc.AlreadyExists "this device has already joined") (pure . Just) (lookup slot (freeSlots edge everyone))
    | T.null text -> pure Nothing
    | caller /= Local -> Rpc.throwRpc Rpc.PermissionDenied "only the edge itself names an invitation's address"
    | otherwise -> do
        address <- maybe (Rpc.throwRpc Rpc.InvalidArgument "the address is not an IPv4 address") pure (parseAddress text)
        pool <- maybe (Rpc.throwRpc Rpc.FailedPrecondition "the pool does not parse") pure (poolOf edge)
        everyone <- edge.store.everyone
        open <- sweep now <$> readTVarIO edge.invitations
        when (any (\invitation -> invitation.address == Just (renderAddress address)) open) (Rpc.throwRpc Rpc.AlreadyExists "an open invitation already names the address")
        case fixedAt pool (takenBy edge everyone) address of
          Left OutsidePool -> Rpc.throwRpc Rpc.InvalidArgument "the address is outside the pool"
          Left AddressTaken -> Rpc.throwRpc Rpc.AlreadyExists "the address is taken"
          Right fixed -> pure (Just (renderAddress fixed))
