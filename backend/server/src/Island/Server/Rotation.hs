module Island.Server.Rotation
  ( encapsulateOrFail
  , rotateWith
  , confirmWith
  , partyOf
  ) where

import Control.Concurrent (withMVar)
import Control.Concurrent.STM (atomically, modifyTVar', readTVar)
import Data.ByteString qualified as ByteString
import Data.Foldable (find)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Island.Core.Authority (Caller (..))
import Island.Core.Keys (KeyError (..), rotated)
import Island.Server.Caller (addressOf, callerOf)
import Island.Server.Config (Coordinator (..), Machine (..))
import Island.Server.Edge (Edge (..), Party (..), Pending (..))
import Island.Server.Env (Clock (..), Journal (..))
import Island.Server.Kem (Encapsulated (..), KemError (..), encapsulate)
import Island.Server.Random (Random (..))
import Island.Server.Store (Store (..), Stored (..))
import Island.Server.Wg (Wg (..), describeWgError)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

encapsulateOrFail :: Edge -> ByteString.ByteString -> IO Encapsulated
encapsulateOrFail edge public =
  encapsulate public >>= \case
    Right encapsulated -> pure encapsulated
    Left WrongLength -> Rpc.throwRpc Rpc.InvalidArgument "the key is not an ML-KEM-768 encapsulation key"
    Left KemFailed -> edge.journal.write "ML-KEM encapsulation failed" >> Rpc.throwRpc Rpc.Internal "the edge could not encapsulate"

partyOf :: Edge -> Rpc.Context -> IO (T.Text, Party, Caller)
partyOf edge context = do
  caller <- callerOf edge context
  everyone <- edge.store.everyone
  case (caller, addressOf context) of
    (Hub, _) -> pure (edge.config.hub.publicKey, HubParty, caller)
    (_, Just address)
      | caller `elem` [Approved, Waiting]
      , Just stored <- find (\candidate -> candidate.address == address) everyone ->
          pure (stored.publicKey, MemberParty stored, caller)
    _ -> Rpc.throwRpc Rpc.PermissionDenied "only enrolled devices and the hub hold a link to the edge"

rotationLifetime :: Integer
rotationLifetime = 60

rotateWith :: Edge -> Rpc.Context -> Wire.RotateRequest -> IO Wire.RotateResponse
rotateWith edge context request = do
  (peer, party, _) <- partyOf edge context
  encapsulated <- encapsulateOrFail edge (request ^. #kemPublicKey)
  let base = case party of
        MemberParty stored -> Just stored.edgeBase
        HubParty -> edge.hubBase
  next <- either (const (Rpc.throwRpc Rpc.Internal "the edge could not derive the next key")) pure (maybe (Left NotAKey) (`rotated` encapsulated.secret) base)
  rotation <- edge.random.rotation
  now <- edge.clock.now
  atomically (modifyTVar' edge.rotations (Map.insert peer Pending{rotation, key = next, expires = now + rotationLifetime}))
  pure (defMessage & #kemCiphertext .~ encapsulated.ciphertext & #rotation .~ rotation)

confirmWith :: Edge -> Rpc.Context -> Wire.ConfirmRequest -> IO Wire.ConfirmResponse
confirmWith edge context request = do
  (peer, party, _) <- partyOf edge context
  now <- edge.clock.now
  let wanted = request ^. #rotation
  waiting <- atomically do
    done <- (== Just wanted) . Map.lookup peer <$> readTVar edge.confirmed
    found <- Map.lookup peer <$> readTVar edge.rotations
    pure case found of
      _ | done -> Right Nothing
      Just pending | pending.rotation == wanted && pending.expires >= now -> Right (Just pending)
      _ -> Left ()
  case waiting of
    Left () -> Rpc.throwRpc Rpc.FailedPrecondition "no rotation of this link is waiting"
    Right Nothing -> pure ()
    Right (Just pending) -> withMVar edge.writing \_ -> do
      case party of
        MemberParty stored -> edge.store.rekeyEdge stored.publicKey pending.key
        HubParty -> pure ()
      edge.wg.setKey edge.config.interface peer pending.key >>= either (\failure -> edge.journal.write (describeWgError failure) >> Rpc.throwRpc Rpc.Internal "the edge could not set the key") pure
      atomically do
        modifyTVar' edge.rotations (Map.delete peer)
        modifyTVar' edge.confirmed (Map.insert peer wanted)
  pure defMessage
