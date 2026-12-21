{-# LANGUAGE TemplateHaskell #-}

module Main (main) where

import Data.Set qualified as Set
import Data.Text qualified as T
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Dump (Endpoint (..))
import Island.Core.News

main :: IO ()
main = defaultMain [checkParallel $$discover]

hubKey, meKey, partnerKey, limitedKey :: T.Text
hubKey = "hub"
meKey = "me"
partnerKey = "partner"
limitedKey = "limited"

reader :: Reader
reader = Reader{hub = hubKey, limited = Set.singleton limitedKey, me = meKey}

genEndpoint :: Gen Endpoint
genEndpoint = Endpoint <$> Gen.element ["192.0.2.1", "198.51.100.7", "203.0.113.9"] <*> Gen.integral (Range.linear 1 65535)

genPartner :: T.Text -> Gen Partner
genPartner publicKey = do
  endpoint <- genEndpoint
  candidates <- Gen.list (Range.linear 0 3) genEndpoint
  start <- Gen.bytes (Range.linear 0 8)
  pure Partner{publicKey, endpoint, candidates, start}

genGlimpse :: Gen Glimpse
genGlimpse = do
  seen <- traverse genPartner [hubKey, partnerKey, limitedKey]
  alive <- Set.fromList <$> Gen.subsequence [hubKey, partnerKey, limitedKey]
  version <- Gen.word64 (Range.linear 0 100)
  hubAt <- Gen.maybe ((,) <$> Gen.element ["192.0.2.50", "203.0.113.1"] <*> Gen.int (Range.linear 1 65535))
  near <- Gen.list (Range.linear 0 3) genEndpoint
  pure Glimpse{seen, alive, version, hubAt, near, services = [], drain = Nothing}

moved :: T.Text -> Endpoint -> Glimpse -> Glimpse
moved key endpoint glimpse = glimpse{seen = [if partner.publicKey == key then partner{endpoint} else partner | partner <- glimpse.seen]}

prop_partner_endpoint_is_news :: Property
prop_partner_endpoint_is_news = property do
  before <- forAll genGlimpse
  endpoint <- forAll (Gen.filter (`notElem` fmap (.endpoint) before.seen) genEndpoint)
  assert (isNews reader before (moved partnerKey endpoint before))

prop_unrelated_member_is_not_news :: Property
prop_unrelated_member_is_not_news = property do
  before <- forAll genGlimpse
  endpoint <- forAll genEndpoint
  let after = (moved limitedKey endpoint before){alive = (if Set.member limitedKey before.alive then Set.delete else Set.insert) limitedKey before.alive}
  assert (not (isNews reader before after))
  assert (isNews reader{limited = Set.empty} before after)

prop_roster_version_is_news_to_everyone :: Property
prop_roster_version_is_news_to_everyone = property do
  before <- forAll genGlimpse
  me <- forAll (Gen.element [hubKey, meKey, partnerKey, limitedKey])
  assert (isNews reader{me} before before{version = before.version + 1})

prop_log_drain_is_news :: Property
prop_log_drain_is_news = property do
  before <- forAll genGlimpse
  url <- forAll (Gen.text (Range.linear 1 20) Gen.alphaNum)
  key <- forAll (Gen.bytes (Range.singleton 32))
  let drained = before{drain = Just (url, key, key)}
  assert (isNews reader before drained)
  assert (isNews reader drained drained{drain = Just ("https://" <> url, key, key)})
  assert (not (isNews reader drained drained))
