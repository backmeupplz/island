module Island.Server.Lockdown
  ( signWith
  , dismissWith
  , offerLockKeyWith
  , membersWith
  , revokeWith
  , historyWith
  , keepWith
  ) where

import Control.Concurrent (withMVar)
import Control.Concurrent.STM (atomically, modifyTVar', readTVarIO, writeTVar)
import Control.Monad (unless, when)
import Data.ByteString qualified as ByteString
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (find, for_)
import Data.Maybe (mapMaybe)
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Island.Core.Authority (Caller (..), Need (..))
import Island.Core.Roster (Admitted (..), LockKey (..), Roster (..), printableName)
import Island.Server.Caller (addressOf, callerOf, freeSlots, isLimited, require)
import Island.Server.Config (Coordinator (..))
import Island.Server.Edge (Edge (..))
import Island.Server.Env (Journal (..))
import Island.Server.Network (networkDigest)
import Island.Server.Roster (RosterProblem (..), Verified (..), approvedKeys, fromWireLock, lockdown, verifySigned, wireLockKey)
import Island.Server.Served (configuredOffer)
import Island.Server.Store (Store (..), Stored (..))
import Island.Server.Wg (Wg (..), describeWgError)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

signWith :: Edge -> Rpc.Context -> Wire.SignRequest -> IO Wire.SignResponse
signWith edge context request = do
  signer <- callerOf edge context
  unless (signer `elem` [Approved, Local, Hub]) (Rpc.throwRpc Rpc.PermissionDenied "this call is for island members")
  previous <- readTVarIO edge.roster
  verified <-
    verifySigned edge.trust previous (request ^. #roster) >>= \case
      Right verified -> pure verified
      Left Incomplete -> do
        atomically (writeTVar edge.proposal (Just (request ^. #roster)))
        edge.journal.write "a change to the lock keys or the network waits for a second trusted device"
        Rpc.throwRpc Rpc.FailedPrecondition "this change to the lock keys or the network needs a second trusted device to countersign"
      Left problem -> Rpc.throwRpc Rpc.FailedPrecondition ("the roster was refused: " <> T.pack (show problem))
  everyone <- edge.store.everyone
  let enrolled member = any (\stored -> stored.publicKey == member.publicKey && stored.address == member.address) everyone
  unless (all enrolled verified.roster.members) (Rpc.throwRpc Rpc.FailedPrecondition "the roster admits a device that is not enrolled at that address")
  let admitted = Set.fromList (fmap (.publicKey) verified.roster.members)
      removed = Set.difference (approvedKeys previous) admitted
  withMVar edge.writing \_ -> do
    for_ verified.descriptor \bytes -> edge.store.keepNetwork False (networkDigest bytes) bytes
    edge.store.keepRoster verified.roster.version (encodeMessage verified.signed)
    for_ removed \key -> do
      edge.store.forget key
      edge.wg.removePeer edge.config.interface key >>= either (edge.journal.write . describeWgError) pure
  atomically do
    writeTVar edge.roster (Just verified)
    writeTVar edge.proposal Nothing
    when (verified.descriptor /= (previous >>= (.descriptor))) (writeTVar edge.offeredNetworks [])
    modifyTVar' edge.generation (+ 1)
    modifyTVar' edge.neighbourhood (+ 1)
  edge.journal.write ("roster version " <> T.pack (show verified.roster.version) <> " admits " <> T.pack (show (Set.size admitted)) <> " members")
  pure defMessage

historyWith :: Edge -> Rpc.Context -> Wire.IslandHistoryRequest -> IO Wire.IslandHistoryResponse
historyWith edge context request = do
  require edge AnyEnrolled context
  caller <- callerOf edge context
  kept <- if caller == Waiting then pure [] else edge.store.rostersAfter (request ^. #after)
  pure (defMessage & #rosters .~ mapMaybe (eitherToMaybe . decodeMessage) kept)

keepWith :: Edge -> Rpc.Context -> Wire.KeepRequest -> IO Wire.KeepResponse
keepWith edge context request = do
  require edge HubOnly context
  let signed = request ^. #roster
  version <- maybe (Rpc.throwRpc Rpc.InvalidArgument "not a roster") (pure . (^. #version)) (eitherToMaybe (decodeMessage (signed ^. #roster)) :: Maybe Wire.Roster)
  withMVar edge.writing \_ -> do
    earliest <- edge.store.earliestRoster
    unless (any (version <) earliest) (Rpc.throwRpc Rpc.FailedPrecondition "the edge holds this roster or none older")
    edge.store.keepRoster version (encodeMessage signed)
  pure defMessage

dismissWith :: Edge -> Rpc.Context -> Wire.DismissRequest -> IO Wire.DismissResponse
dismissWith edge context request = do
  require edge ApprovedOnly context
  let key = request ^. #publicKey
  approved <- approvedKeys <$> readTVarIO edge.roster
  everyone <- edge.store.everyone
  when (Set.member key approved || not (any (\stored -> stored.publicKey == key) everyone)) (Rpc.throwRpc Rpc.FailedPrecondition "only a device waiting for approval can be dismissed")
  forgetDevice edge key
  pure defMessage

revokeWith :: Edge -> Rpc.Context -> Wire.RevokeRequest -> IO Wire.RevokeResponse
revokeWith edge context request = do
  require edge LocalOnly context
  let key = request ^. #publicKey
  approved <- approvedKeys <$> readTVarIO edge.roster
  everyone <- edge.store.everyone
  unless (any (\stored -> stored.publicKey == key) everyone) (Rpc.throwRpc Rpc.NotFound "no enrolled device has this key")
  when (lockdown edge.trust && Set.member key approved) (Rpc.throwRpc Rpc.FailedPrecondition "under lockdown a member leaves by a signed roster")
  forgetDevice edge key
  pure defMessage

forgetDevice :: Edge -> T.Text -> IO ()
forgetDevice edge key = do
  withMVar edge.writing \_ -> do
    edge.store.forget key
    edge.wg.removePeer edge.config.interface key >>= either (edge.journal.write . describeWgError) pure
  atomically (modifyTVar' edge.generation (+ 1) >> modifyTVar' edge.neighbourhood (+ 1))
  edge.journal.write ("removed " <> key)

offerLockKeyWith :: Edge -> Rpc.Context -> Wire.OfferLockKeyRequest -> IO Wire.OfferLockKeyResponse
offerLockKeyWith edge context request = do
  require edge ApprovedOnly context
  caller <- callerOf edge context
  let key = fromWireLock (request ^. #key)
  when (ByteString.length key.ed25519 /= 32 || ByteString.length key.mlDsa /= 1952 || not (printableName key.name)) (Rpc.throwRpc Rpc.InvalidArgument "not a lock key")
  everyone <- edge.store.everyone
  offered <- edge.store.offeredLocks
  owner <-
    if caller == Local || key.recovery
      then pure "recovery"
      else maybe (Rpc.throwRpc Rpc.PermissionDenied "lock keys are offered by members") (pure . (.publicKey)) (find (\stored -> Just stored.address == addressOf context) everyone)
  when (length offered >= 8) (Rpc.throwRpc Rpc.ResourceExhausted "too many lock keys are waiting to be trusted")
  edge.store.offerLock (TE.encodeUtf8 owner) (encodeMessage (wireLockKey key))
  edge.journal.write ("lock key offered by " <> key.name)
  pure defMessage

membersWith :: Edge -> Rpc.Context -> Wire.MembersRequest -> IO Wire.MembersResponse
membersWith edge context _ = do
  require edge AnyEnrolled context
  caller <- callerOf edge context
  listed <- edge.store.everyone
  current <- readTVarIO edge.roster
  offered <- if caller == Waiting then pure [] else edge.store.offeredLocks
  proposal <- readTVarIO edge.proposal
  configured <- if caller == Waiting then pure Nothing else configuredOffer edge
  offeredNetworks <- if caller == Waiting then pure [] else readTVarIO edge.offeredNetworks
  let approved = approvedKeys current
      everyone = if caller == Waiting then filter (\device -> Just device.address == addressOf context) listed else listed
  pure
    ( defMessage
        & #members
          .~ [ defMessage
                 & #name .~ stored.name
                 & #publicKey .~ stored.publicKey
                 & #address .~ stored.address
                 & #joinedUnix .~ fromIntegral stored.joined
                 & #approved .~ (not (lockdown edge.trust) || Set.member stored.publicKey approved)
             | stored <- everyone
             ]
        & #maybe'roster .~ (if caller == Waiting then Nothing else fmap (.signed) current)
        & #maybe'proposal .~ (if caller == Waiting then Nothing else proposal)
        & #offeredLockKeys .~ mapMaybe (eitherToMaybe . decodeMessage) offered
        & #offeredNetworks .~ maybe id (\bytes -> (bytes :) . filter (/= bytes)) configured offeredNetworks
        & #limitedSlots .~ (if caller `elem` [Approved, Local] && not (any (isLimited edge) (addressOf context)) then [defMessage & #name .~ name & #address .~ address | (name, address) <- freeSlots edge listed] else [])
    )
