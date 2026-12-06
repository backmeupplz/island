module Island.Server.MachinePairs
  ( machineServer
  ) where

import Control.Concurrent.STM (atomically, readTVar, readTVarIO, writeTVar)
import Control.Monad (unless, void, when)
import Data.Foldable (find, fold)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Island.Core.Keys (answerBytes, answerProof, offerDigest, offerProof, paired)
import Island.Core.Roster (Admitted (..), Roster (..))
import Island.Server.Caller (addressOf)
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.Kem (Encapsulated (..), encapsulate)
import Island.Server.MachineService (MachineServer (..))
import Island.Server.Neighbours (Mesh (..), Tables (..), adopt, currentKey, identityKey)
import Island.Server.Roster (Verified (..))
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

machineServer :: Mesh -> MachineServer
machineServer mesh = MachineServer{pair = answer mesh}

answer :: Mesh -> Rpc.Context -> Wire.MachinePairRequest -> IO Wire.MachinePairResponse
answer mesh context request = do
  held <- readTVarIO mesh.tables.roster
  member <- maybe (Rpc.throwRpc Rpc.PermissionDenied "this call is for island members") pure (find (\admitted -> Just admitted.address == addressOf context) (foldMap (.roster.members) held))
  when (Set.member member.address mesh.limited) do
    mesh.journal.write ("a pair offer from " <> member.publicKey <> " was refused: a limited member pairs only with the hub")
    Rpc.throwRpc Rpc.PermissionDenied "a limited member pairs only with the hub"
  now <- systemClock.now
  let offer = request ^. #offer
      kem = offer ^. #kemPublicKey
      issued = fromIntegral (offer ^. #issuedUnix)
      from = member.publicKey
  identity <- identityKey mesh from
  let proven = any (\key -> offerProof key from mesh.own kem issued == Just (offer ^. #proof)) identity
      timely = abs (now - issued) <= 30
  fresh <- atomically do
    done <- readTVar mesh.tables.answered
    let digest = offerDigest kem
        unseen = Set.notMember digest done
    when (unseen && proven && timely) (writeTVar mesh.tables.answered (Set.insert digest (if Set.size done > 1024 then Set.empty else done)))
    pure unseen
  unless (fresh && proven && timely && offer ^. #peerKey == mesh.own) do
    mesh.journal.write ("a pair offer from " <> from <> " was refused")
    Rpc.throwRpc Rpc.FailedPrecondition "the offer was refused"
  encapsulated <- encapsulate kem >>= either (const (Rpc.throwRpc Rpc.InvalidArgument "the offer's key is not an ML-KEM-768 key")) pure
  key <- either (const (Rpc.throwRpc Rpc.Internal "the pair key could not be derived")) pure (paired mesh.own from encapsulated.secret)
  previous <- currentKey mesh from
  void (trySync (adopt mesh from previous key))
  let bytes = answerBytes from mesh.own kem encapsulated.ciphertext
  pure (defMessage & #answer .~ (defMessage & #kemCiphertext .~ encapsulated.ciphertext & #proof .~ fold (identity >>= (`answerProof` bytes))))
