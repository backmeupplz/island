{-# LANGUAGE TemplateHaskell #-}

module Main (main) where

import Control.Exception (evaluate)
import Control.Monad (foldM)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Text qualified as T
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Dump (Endpoint (..), PeerState (..))
import Island.Core.Hub (pairingHints)
import Island.Core.Sampler
import Island.Core.Streams (reopenAfter, reopensAtOnce)
import System.Mem (performMajorGC)
import System.Mem.Weak (deRefWeak, mkWeakPtr)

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

prop_a_peer_first_seen_without_a_handshake_has_180_s_before_it_is_silent :: Property
prop_a_peer_first_seen_without_a_handshake_has_180_s_before_it_is_silent = property do
  first <- forAll (Gen.integral (Range.linear 10_000 20_000))
  handshake <- forAll (Gen.choice [pure 0, Gen.integral (Range.linear 1 (first - silentAfter))])
  early <- forAll (Gen.integral (Range.linear first (first + silentAfter - 1)))
  let peer = PeerState "member" Nothing handshake
      (seen, transitions) = sample first [peer] Map.empty
  transitions === [Handshook "member" handshake | handshake > 0]
  let (waiting, quiet) = sample early [peer] seen
  quiet === []
  snd (sample (first + silentAfter) [peer] waiting) === [Silent "member"]

prop_a_recreated_peer_has_the_180_s_again :: Property
prop_a_recreated_peer_has_the_180_s_again = property do
  handshake <- forAll (Gen.integral (Range.linear 1 10_000))
  recreated <- forAll (Gen.integral (Range.linear (handshake + 1) (handshake + 10 * silentAfter)))
  let alive = fst (sample handshake [PeerState "member" Nothing handshake] Map.empty)
      (fresh, transitions) = sample recreated [PeerState "member" Nothing 0] alive
  transitions === []
  snd (sample (recreated + silentAfter - 1) [PeerState "member" Nothing 0] fresh) === []
  snd (sample (recreated + silentAfter) [PeerState "member" Nothing 0] fresh) === [Silent "member"]

prop_a_stream_that_failed_or_dropped_soon_never_reopens_at_once :: Property
prop_a_stream_that_failed_or_dropped_soon_never_reopens_at_once = property do
  lasted <- forAll (Gen.integral (Range.linear 0 (10 * reopenAfter)))
  reopensAtOnce False lasted === False
  reopensAtOnce True lasted === (lasted >= reopenAfter)

prop_a_removed_peer_is_published_once_as_forgotten :: Property
prop_a_removed_peer_is_published_once_as_forgotten = property do
  peers <- forAll (Gen.filter (not . null) genPeers)
  gone <- forAll (Gen.element peers)
  let now = 100_000
      rest = filter ((/= gone.publicKey) . (.publicKey)) peers
      (removed, transitions) = sample now rest (fst (sample now peers Map.empty))
  transitions === [Forgotten gone.publicKey]
  snd (sample now rest removed) === []

prop_a_cleared_endpoint_is_published_once_as_forgotten :: Property
prop_a_cleared_endpoint_is_published_once_as_forgotten = property do
  endpoint <- forAll genEndpoint
  handshake <- forAll (Gen.integral (Range.linear 0 100_000))
  let now = 100_000
      known = fst (sample now [PeerState "member" (Just endpoint) handshake] Map.empty)
      (cleared, transitions) = sample now [PeerState "member" Nothing handshake] known
  transitions === [Forgotten "member"]
  snd (sample now [PeerState "member" Nothing handshake] cleared) === []

prop_a_re_enrolled_key_without_a_handshake_is_no_longer_a_pairing_hint_after_the_next_sample :: Property
prop_a_re_enrolled_key_without_a_handshake_is_no_longer_a_pairing_hint_after_the_next_sample = property do
  endpoint <- forAll genEndpoint
  handshake <- forAll (Gen.integral (Range.linear 1 100_000))
  -- The edge forgets the member and adds the same key again, with no endpoint and no handshake yet: either sampled
  -- apart, or both within one sample.
  removedFirst <- forAll Gen.bool
  let now = 100_000
      member = PeerState "member" (Just endpoint) handshake
      again = PeerState "member" Nothing 0
      readings = [[member]] <> [[] | removedFirst] <> [[again]]
      -- Edge.watchSightings: the hints are refreshed from the latest reading whenever a sample publishes a transition.
      edge (sampled, held) (at, peers) =
        let (after, transitions) = sample at peers sampled
         in (after, if null transitions then held else pairingHints ["hub"] peers)
      (_, hints) = foldl' edge (Map.empty, Map.empty) [(now, reading) | reading <- readings]
  hints === Map.empty

prop_only_a_link_coming_alive_or_moving_revives_a_failed_publish :: Property
prop_only_a_link_coming_alive_or_moving_revives_a_failed_publish = property do
  endpoint <- forAll genEndpoint
  at <- forAll (Gen.integral (Range.linear 1 100_000))
  fmap revives [Moved "peer" endpoint, Alive "peer", Handshook "peer" at, Silent "peer", Forgotten "peer"] === [True, True, False, False, False]
  fmap (concerning "peer") [Forgotten "peer", Forgotten "other"] === [False, False]

prop_an_hour_of_samples_of_live_peers_lets_every_earlier_sample_go :: Property
prop_an_hour_of_samples_of_live_peers_lets_every_earlier_sample_go = withTests 10 $ property do
  peers <- forAll (Gen.filter (not . null) genPeers)
  start <- forAll (Gen.integral (Range.linear 100_000 100_500))
  let at now = [PeerState peer.publicKey peer.endpoint (now - 1) | peer <- peers]
      next before now = let (after, transitions) = sample now (at now) before in after <$ evaluate (length transitions)
  released <- evalIO do
    first <- next Map.empty start
    earliest <- mkWeakPtr first Nothing
    latest <- foldM next first [start + 1 .. start + 3600]
    performMajorGC
    gone <- isNothing <$> deRefWeak earliest
    gone <$ evaluate (Map.size latest)
  released === True
