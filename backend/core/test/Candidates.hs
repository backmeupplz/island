module Main (main) where

import Data.ByteString qualified as ByteString
import Data.Foldable (for_)
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Candidate (Ladder (..), Trial (..))
import Island.Core.Candidate qualified as Candidate
import Island.Core.Dump (Endpoint (..))
import Island.Core.Mesh (freshFor)
import Island.Core.WireGuard (Allowed (..), IpAddress (..), renderIp)

main :: IO ()
main = defaultMain [checkParallel $$discover]

island :: Allowed
island = Allowed{address = V4 (ByteString.pack [10, 66, 0, 0]), prefix = 24}

genIp :: Gen IpAddress
genIp = Gen.choice [V4 <$> Gen.bytes (Range.singleton 4), V6 <$> Gen.bytes (Range.singleton 16), V6 . ByteString.pack . (<> replicate 12 0) <$> Gen.list (Range.singleton 4) (Gen.word8 Range.constantBounded)]

genEndpoint :: Gen Endpoint
genEndpoint = Endpoint . renderIp <$> genIp <*> Gen.word16 (Range.linear 1 65535)

prop_candidate_addresses_round_trip :: Property
prop_candidate_addresses_round_trip = property do
  address <- forAll genIp
  Candidate.parseIp (renderIp address) === Just address

prop_candidate_addresses_refuse_others :: Property
prop_candidate_addresses_refuse_others = withTests 1 $ property do
  for_ ["", "::1::", "1:2:3:4:5:6:7:8:9", "12345::", "fe80::1%eth0", "10.0.0", "1::2::3", "::ffff:10.0.0.1", "host.local"] \text ->
    Candidate.parseIp text === Nothing
  Candidate.parseIp "::" === Just (V6 (ByteString.replicate 16 0))

prop_only_local_candidates_are_accepted :: Property
prop_only_local_candidates_are_accepted = withTests 1 $ property do
  let offered host = Endpoint{host, port = 51820}
      kept = fmap (.host) (Candidate.accepted island (fmap offered ["192.168.1.23", "10.1.2.3", "172.16.0.9", "172.32.0.9", "169.254.7.7", "fd12:3456::1", "2001:db8::7", "fe80::1", "203.0.113.4", "127.0.0.1", "10.66.0.21", "100.64.0.1", "224.0.0.1", "ff02::1", "::1", "2001:DB8::8", "2001:db8:0:0::9"]))
  kept === ["192.168.1.23", "10.1.2.3", "172.16.0.9", "169.254.7.7", "fd12:3456::1", "2001:db8::7"]
  Candidate.accepted island [Endpoint{host = "192.168.1.23", port = 0}] === []

prop_candidates_are_bounded_and_unique :: Property
prop_candidates_are_bounded_and_unique = property do
  offered <- forAll (Gen.list (Range.linear 0 40) genEndpoint)
  let kept = Candidate.accepted island offered
  assert (length kept <= Candidate.most)
  Set.size (Set.fromList kept) === length kept
  for_ kept \endpoint -> do
    address <- evalMaybe (Candidate.parseIp endpoint.host)
    assert (Candidate.local address)
    assert (not (Candidate.within island address))
    assert (endpoint `elem` offered)

prop_a_machine_offers_its_lan_and_never_the_island :: Property
prop_a_machine_offers_its_lan_and_never_the_island = withTests 1 $ property do
  let ip = fromMaybe (V4 mempty) . Candidate.parseIp
  Candidate.candidatesOf island 40123 (fmap ip ["127.0.0.1", "10.66.0.2", "192.168.1.20", "fe80::2", "fd00::20", "203.0.113.9"])
    === [Endpoint{host = "192.168.1.20", port = 40123}, Endpoint{host = "fd00::20", port = 40123}]

prop_the_ladder_tries_the_shared_lan_first :: Property
prop_the_ladder_tries_the_shared_lan_first = withTests 1 $ property do
  let ip = fromMaybe (V4 mempty) . Candidate.parseIp
      at host = Endpoint{host, port = 51820}
      public = at "192.168.1.1"
      offered = [at "10.9.9.9", at "192.168.1.23", at "fd00::23", at "192.168.1.1"]
  Candidate.ladderOf [ip "192.168.1.40", ip "fd00::40"] (Just public) offered
    === Just Ladder{tries = [at "192.168.1.23", at "fd00::23", at "192.168.1.1", at "10.9.9.9"], rest = public}
  Candidate.ladderOf [ip "172.20.0.5"] (Just public) offered
    === Just Ladder{tries = [at "192.168.1.1", at "10.9.9.9", at "192.168.1.23", at "fd00::23"], rest = public}
  Candidate.ladderOf [ip "10.0.2.15", ip "192.168.1.40"] (Just public) (at "10.0.2.15" : offered)
    === Just Ladder{tries = [at "192.168.1.23", at "192.168.1.1", at "10.9.9.9", at "fd00::23"], rest = public}
  Candidate.ladderOf [] Nothing [] === Nothing
  Candidate.ladderOf [] Nothing [at "10.9.9.9"] === Just Ladder{tries = [at "10.9.9.9"], rest = at "10.9.9.9"}

prop_a_trial_tries_each_rung_then_rests :: Property
prop_a_trial_tries_each_rung_then_rests = property do
  first <- forAll genEndpoint
  more <- forAll (Gen.list (Range.linear 0 4) genEndpoint)
  rest <- forAll genEndpoint
  start <- forAll (Gen.integral (Range.linear @Integer 1000 100000))
  let tries = first : more
      ladder = Ladder{tries, rest}
      walk = scanl (\trial now -> Candidate.step now 0 (Just ladder) trial) (Candidate.step start 0 (Just ladder) Nothing) [start + 1 .. start + 400]
      shown = [Candidate.chosen trial | Just trial <- walk]
      expected = concatMap (replicate (fromInteger Candidate.tryFor)) tries <> replicate (fromInteger Candidate.restFor) rest <> replicate (fromInteger Candidate.tryFor) first
  take (length expected) shown === expected

prop_a_fresh_handshake_holds_the_endpoint :: Property
prop_a_fresh_handshake_holds_the_endpoint = property do
  first <- forAll genEndpoint
  more <- forAll (Gen.list (Range.linear 1 4) genEndpoint)
  now <- forAll (Gen.integral (Range.linear @Integer 1000 100000))
  later <- forAll (Gen.integral (Range.linear @Integer 0 (freshFor - 1)))
  let ladder = Ladder{tries = first : more, rest = first}
      trial = Trial{ladder, index = 1, since = now}
      other = Ladder{tries = more <> [first], rest = first}
      answered = now + 500 - later
  Candidate.step (now + 500) answered (Just ladder) (Just trial) === Just trial
  Candidate.step (now + 500) answered (Just other) (Just trial) === Just trial
  Candidate.step (now + 500) answered (Just ladder) Nothing === Nothing
  Candidate.step (now + 500) 0 (Just other) (Just trial) === Just (if other == ladder then trial{index = 2, since = now + 500} else Trial{ladder = other, index = 0, since = now + 500})
  Candidate.step now 0 Nothing (Just trial) === Nothing
