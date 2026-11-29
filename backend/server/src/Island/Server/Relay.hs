module Island.Server.Relay
  ( pairWith
  , answerWith
  , offersFor
  ) where

import Control.Concurrent.STM (STM, atomically, check, modifyTVar', newEmptyTMVarIO, orElse, readTVar, readTVarIO, registerDelay, takeTMVar, tryPutTMVar)
import Control.Monad (unless, void)
import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Authority (Caller (..))
import Island.Core.Mesh (pairAllowed)
import Island.Server.Caller (limitedKeys)
import Island.Server.Config (Coordinator (..), Machine (..))
import Island.Server.Edge (Edge (..), Offer (..))
import Island.Server.Kem (ciphertextLength, publicKeyLength)
import Island.Server.Random (Random (..))
import Island.Server.Roster (approvedKeys, lockdown)
import Island.Server.Rotation (partyOf)
import Island.Server.Store (Store (..), Stored (..))
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

answerWithin :: Int
answerWithin = 10_000_000

pairWith :: Edge -> Rpc.Context -> Wire.PairRequest -> IO Wire.PairResponse
pairWith edge context request = do
  (me, _, caller) <- partyOf edge context
  unless (caller `elem` [Approved, Hub]) (Rpc.throwRpc Rpc.PermissionDenied "only approved members pair")
  approved <- approvedKeys <$> readTVarIO edge.roster
  stored <- edge.store.everyone
  let everyone = Set.fromList (fmap (.publicKey) stored)
      peer = request ^. #peerKey
      known = peer == edge.config.hub.publicKey || Set.member peer (if lockdown edge.trust then approved else everyone)
  unless (known && peer /= me) (Rpc.throwRpc Rpc.NotFound "no approved member has this key")
  unless (pairAllowed edge.config.hub.publicKey (limitedKeys edge stored) me peer) (Rpc.throwRpc Rpc.PermissionDenied "a limited member pairs only with the hub")
  unless (ByteString.length (request ^. #kemPublicKey) == publicKeyLength) (Rpc.throwRpc Rpc.InvalidArgument "the key is not an ML-KEM-768 encapsulation key")
  offer <- edge.random.rotation
  answer <- newEmptyTMVarIO
  atomically (modifyTVar' edge.offers (Map.insert offer Offer{offer, from = me, to = peer, kemPublic = request ^. #kemPublicKey, proof = ByteString.take 32 (request ^. #proof), issued = request ^. #issuedUnix, answer}))
  timer <- registerDelay answerWithin
  answered <- atomically ((Just <$> takeTMVar answer) `orElse` (Nothing <$ (readTVar timer >>= check)))
  atomically (modifyTVar' edge.offers (Map.delete offer))
  maybe (Rpc.throwRpc Rpc.Unavailable "the other side did not answer") (\reply -> pure (defMessage & #kemCiphertext .~ reply ^. #kemCiphertext & #proof .~ reply ^. #proof & #ed25519Signature .~ reply ^. #ed25519Signature & #mlDsaSignature .~ reply ^. #mlDsaSignature)) answered

answerWith :: Edge -> Rpc.Context -> Wire.AnswerRequest -> IO Wire.AnswerResponse
answerWith edge context request = do
  (me, _, caller) <- partyOf edge context
  unless (caller `elem` [Approved, Hub]) (Rpc.throwRpc Rpc.PermissionDenied "only approved members pair")
  waiting <- Map.lookup (request ^. #offer) <$> readTVarIO edge.offers
  case waiting of
    Just offer | offer.to == me && ByteString.length (request ^. #kemCiphertext) == ciphertextLength -> do
      atomically (void (tryPutTMVar offer.answer request))
      pure defMessage
    _ -> Rpc.throwRpc Rpc.NotFound "no offer for this device has this number"

offersFor :: Edge -> T.Text -> STM [Wire.PairOffer]
offersFor edge key = do
  waiting <- readTVar edge.offers
  pure [defMessage & #offer .~ offer.offer & #fromKey .~ offer.from & #kemPublicKey .~ offer.kemPublic & #proof .~ offer.proof & #issuedUnix .~ offer.issued | offer <- Map.elems waiting, offer.to == key]
