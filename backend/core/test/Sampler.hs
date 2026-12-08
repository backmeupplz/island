module Main (main) where

import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Dump (Endpoint (..), PeerState (..))
import Island.Core.Sampler

main :: IO ()
main = defaultMain [checkParallel $$discover]

genEndpoint :: Gen Endpoint
genEndpoint = Endpoint <$> Gen.element ["192.0.2.1", "198.51.100.7", "2001:db8::1"] <*> Gen.integral (Range.linear 1 65535)

genPeers :: Gen [PeerState]
genPeers = do
  count <- Gen.int (Range.linear 0 6)
  traverse
    (\index -> PeerState (T.pack ("peer" <> show index)) <$> Gen.maybe genEndpoint <*> Gen.integral (Range.linear 0 100_000))
    [1 .. count]

prop_the_sampler_publishes_nothing_when_nothing_changed :: Property
prop_the_sampler_publishes_nothing_when_nothing_changed = property do
  peers <- forAll genPeers
  now <- forAll (Gen.integral (Range.linear 100_000 100_500))
  let (first, _) = sample now peers Map.empty
  snd (sample now peers first) === []

prop_a_handshake_after_silence_is_alive :: Property
prop_a_handshake_after_silence_is_alive = property do
  before <- forAll (Gen.integral (Range.linear 0 10_000))
  now <- forAll (Gen.integral (Range.linear (before + silentAfter) (before + 10 * silentAfter)))
  fresh <- forAll (Gen.integral (Range.linear (now - silentAfter + 1) now))
  let silent = fst (sample now [PeerState "home" Nothing before] Map.empty)
  snd (sample now [PeerState "home" Nothing fresh] silent) === [Handshook "home" fresh, Alive "home"]

prop_180_s_without_a_handshake_is_silent :: Property
prop_180_s_without_a_handshake_is_silent = property do
  handshake <- forAll (Gen.integral (Range.linear 1 10_000))
  early <- forAll (Gen.integral (Range.linear handshake (handshake + silentAfter - 1)))
  late <- forAll (Gen.integral (Range.linear (handshake + silentAfter) (handshake + 10 * silentAfter)))
  let peer = PeerState "edge" Nothing handshake
      alive = fst (sample early [peer] Map.empty)
  snd (sample (handshake + silentAfter - 1) [peer] alive) === []
  let (silent, transitions) = sample late [peer] alive
  transitions === [Silent "edge"]
  snd (sample (late + 1) [peer] silent) === []

prop_a_new_endpoint_is_published_once :: Property
prop_a_new_endpoint_is_published_once = property do
  first <- forAll genEndpoint
  second <- forAll (Gen.filter (/= first) genEndpoint)
  let now = 1_000
      sampled = fst (sample now [PeerState "hub" (Just first) 0] Map.empty)
      (moved, transitions) = sample now [PeerState "hub" (Just second) 0] sampled
  transitions === [Moved "hub" second]
  snd (sample (now + 1) [PeerState "hub" (Just second) 0] moved) === []
