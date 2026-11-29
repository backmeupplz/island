module Approval
  ( approvalTests
  ) where

import Control.Monad (foldM)
import Data.ByteString qualified as ByteString
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word64)
import Hedgehog
import Island.Core.Address (Address (..), Pool (..))
import Island.Core.Roster (LockKey (..), Policy (..), Roster (..), RosterError (..), rosterDigest)
import Island.Server.Lock (LockPrivate, LockPublic (..), lockKeyPair)
import Island.Server.Network (content, encodeNetwork, following, networkDigest)
import Island.Server.Roster (RosterProblem (..), Trust (..), Verified (..), carrying, countersign, signRoster, verifySigned)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire
import Descriptor (genNetwork)

approvalTests :: Group
approvalTests = $$discover

type Signer = (LockPublic, LockPrivate)

lockOf :: T.Text -> Bool -> Signer -> LockKey
lockOf name recovery (public, _) = LockKey{ed25519 = public.ed25519, mlDsa = public.mlDsa, name, recovery}

trustFor :: [LockKey] -> Trust
trustFor genesis =
  Trust
    { policy = Policy{pool = Pool{first = Address 10, last = Address 20}, reservedKeys = Set.empty, reservedAddresses = Set.empty, minVersion = 0, pinnedDigest = Nothing}
    , genesis
    }

moved :: Roster -> Word64 -> ByteString.ByteString -> ByteString.ByteString -> Roster
moved roster version previous network = Roster{version, members = roster.members, lockKeys = roster.lockKeys, previous, network}

after :: Verified -> Word64 -> Roster
after verified version = moved verified.roster version (rosterDigest (verified.signed ^. #roster)) verified.roster.network

refused :: RosterProblem -> IO (Either RosterProblem Verified) -> PropertyT IO ()
refused problem checking = evalIO checking >>= either (=== problem) (const failure)

made :: PropertyT IO Signer
made = evalMaybe =<< evalIO lockKeyPair

signedBy :: [Signer] -> Roster -> PropertyT IO Wire.SignedRoster
signedBy signers roster = case signers of
  [] -> failure
  (public, private) : rest -> do
    first <- evalMaybe =<< evalIO (signRoster public private roster)
    foldM (\signed (otherPublic, otherPrivate) -> evalMaybe =<< evalIO (countersign otherPublic otherPrivate signed)) first rest

data Island = Island
  { trust :: Trust
  , alpha :: Signer
  , beta :: Signer
  , first :: Verified
  , genesis :: ByteString.ByteString
  , next :: ByteString.ByteString
  }

island :: PropertyT IO Island
island = do
  alpha <- made
  beta <- made
  started <- forAll genNetwork
  changed <- forAll genNetwork
  let keys = [lockOf "alpha" False alpha, lockOf "beta" False beta]
      trust = trustFor keys
      genesis = encodeNetwork (content started)
      roster = Roster{version = 1, members = [], lockKeys = keys, previous = mempty, network = mempty}
  signed <- signedBy [alpha] roster
  first <- evalEither =<< evalIO (verifySigned trust Nothing signed)
  pure Island{trust, alpha, beta, first, genesis, next = following genesis changed}

changeTo :: Island -> ByteString.ByteString -> Roster
changeTo held bytes = moved (after held.first 2) 2 (rosterDigest (held.first.signed ^. #roster)) (networkDigest bytes)

prop_a_new_version_needs_two_trusted_devices :: Property
prop_a_new_version_needs_two_trusted_devices = withTests 5 $ property do
  held <- island
  let candidate = changeTo held held.next
  once <- carrying held.next <$> signedBy [held.alpha] candidate
  refused Incomplete (verifySigned held.trust (Just held.first) once)
  twice <- carrying held.next <$> signedBy [held.alpha, held.alpha] candidate
  refused Incomplete (verifySigned held.trust (Just held.first) twice)
  both <- carrying held.next <$> signedBy [held.alpha, held.beta] candidate
  approved <- evalEither =<< evalIO (verifySigned held.trust (Just held.first) both)
  approved.descriptor === Just held.next
  approved.roster.network === networkDigest held.next
  member <- carrying "padding the edge added" <$> signedBy [held.alpha] (after approved 3)
  later <- evalEither =<< evalIO (verifySigned held.trust (Just approved) member)
  later.descriptor === Just held.next
  later.signed ^. #network === ""

prop_the_recovery_key_alone_approves_a_version :: Property
prop_the_recovery_key_alone_approves_a_version = withTests 3 $ property do
  held <- island
  recovery <- made
  let keys = held.first.roster.lockKeys <> [lockOf "recovery" True recovery]
  base <- signedBy [held.alpha, held.beta] Roster{version = 2, members = [], lockKeys = keys, previous = rosterDigest (held.first.signed ^. #roster), network = mempty}
  trusted <- evalEither =<< evalIO (verifySigned held.trust (Just held.first) base)
  let candidate = moved (after trusted 3) 3 (rosterDigest (trusted.signed ^. #roster)) (networkDigest held.next)
  alone <- carrying held.next <$> signedBy [recovery] candidate
  approved <- evalEither =<< evalIO (verifySigned held.trust (Just trusted) alone)
  approved.descriptor === Just held.next

prop_unsigned_and_hub_signed_versions_are_refused :: Property
prop_unsigned_and_hub_signed_versions_are_refused = withTests 3 $ property do
  held <- island
  hub <- made
  let candidate = changeTo held held.next
  signed <- carrying held.next <$> signedBy [held.alpha, held.beta] candidate
  let unsigned = signed & #signer .~ "" & #ed25519Signature .~ "" & #mlDsaSignature .~ "" & #countersignatures .~ []
  refused UnknownSigner (verifySigned held.trust (Just held.first) unsigned)
  byHub <- carrying held.next <$> signedBy [hub] candidate
  refused UnknownSigner (verifySigned held.trust (Just held.first) byHub)
  hubTwice <- carrying held.next <$> signedBy [held.alpha, hub] candidate
  refused Incomplete (verifySigned held.trust (Just held.first) hubTwice)

prop_versions_the_edge_forges_are_refused :: Property
prop_versions_the_edge_forges_are_refused = withTests 5 $ property do
  held <- island
  other <- forAll genNetwork
  let candidate = changeTo held held.next
      forged = following held.genesis other
  signed <- signedBy [held.alpha, held.beta] candidate
  refused (Rejected NetworkMissing) (verifySigned held.trust (Just held.first) signed)
  refused (Rejected NetworkMissing) (verifySigned held.trust (Just held.first) (carrying forged signed))
  refused (Rejected NetworkMissing) (verifySigned held.trust (Just held.first) (carrying "not a network" signed))
  let renamed = signed & #roster .~ (signed ^. #roster <> ByteString.pack [0x2a, 0x00])
  refused BadSignature (verifySigned held.trust (Just held.first) (carrying held.next renamed))
  unchanged <- signedBy [held.alpha] (after held.first 2)
  plain <- evalEither =<< evalIO (verifySigned held.trust (Just held.first) (carrying forged unchanged))
  plain.descriptor === Nothing
  plain.signed ^. #network === ""

prop_versions_chain_from_the_one_in_force :: Property
prop_versions_chain_from_the_one_in_force = withTests 5 $ property do
  held <- island
  later <- forAll genNetwork
  approved <- evalEither =<< evalIO . verifySigned held.trust (Just held.first) . carrying held.next =<< signedBy [held.alpha, held.beta] (changeTo held held.next)
  let base = after approved 3
      towards bytes = moved base 3 base.previous bytes
      linked = following held.next later
      stale = following held.genesis later
  onward <- carrying linked <$> signedBy [held.alpha, held.beta] (towards (networkDigest linked))
  taken <- evalEither =<< evalIO (verifySigned held.trust (Just approved) onward)
  taken.descriptor === Just linked
  skipped <- carrying stale <$> signedBy [held.alpha, held.beta] (towards (networkDigest stale))
  refused (Rejected NetworkUnlinked) (verifySigned held.trust (Just approved) skipped)
  back <- signedBy [held.alpha, held.beta] (towards mempty)
  refused (Rejected NetworkUnlinked) (verifySigned held.trust (Just approved) back)
