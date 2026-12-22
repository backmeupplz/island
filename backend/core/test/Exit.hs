{-# LANGUAGE TemplateHaskell #-}

module Main (main) where

import Data.ByteString qualified as ByteString
import Data.List (sort)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Address (Address (..), Pool (..))
import Island.Core.Candidate (within)
import Island.Core.Exit
import Island.Core.Netlink (Message (..), decodeMessages, encodeMessage)
import Island.Core.Route (Rule (..), decodeRule, rule)
import Island.Core.WireGuard (Allowed (..), IpAddress (..), subnetOf)

main :: IO ()
main = defaultMain [checkParallel $$discover]

genAddress :: Gen IpAddress
genAddress = V4 <$> Gen.bytes (Range.singleton 4)

genNetwork :: Gen Allowed
genNetwork = fmap subnetOf (Allowed <$> genAddress <*> Gen.word8 (Range.linear 1 32))

prop_the_internet_but_some_networks_holds_every_other_address_once :: Property
prop_the_internet_but_some_networks_holds_every_other_address_once = property do
  holes <- forAll (Gen.list (Range.linear 0 8) genNetwork)
  -- Any address, and those at the edges of a hole, where an off by one would show.
  address <- forAll (Gen.choice (genAddress : [Gen.element [hole.address, (subnetOf hole).address] | hole <- holes]))
  let holding = length (filter (`within` address) (internetBut holes))
  holding === (if any (`within` address) holes then 0 else 1)

prop_the_internet_but_nothing_is_one_route :: Property
prop_the_internet_but_nothing_is_one_route = withTests 1 $ property do
  internetBut [] === [Allowed{address = V4 (ByteString.replicate 4 0), prefix = 0}]
  internetBut [Allowed{address = V4 (ByteString.replicate 4 0), prefix = 0}] === []
  sort (fmap (.prefix) (internetBut [Allowed{address = V4 (ByteString.pack [203, 0, 113, 3]), prefix = 32}])) === [1 .. 32]

prop_what_an_exit_forwards_is_one_transaction :: Property
prop_what_an_exit_forwards_is_one_transaction = withTests 1 $ property do
  let host masquerades =
        Forwarding
          { interface = "island"
          , island = Allowed{address = V4 (ByteString.pack [10, 20, 0, 1]), prefix = 24}
          , members = Pool{first = Address 0x0a14000a, last = Address 0x0a140014}
          , refused = [Address 0x0a140012]
          , resolver = Just (Address 0xc0a80105)
          , masquerades
          , sheltered = False
          }
      installed = forwardingBatch 1 (Just (host True))
  -- One limited member and the five ranges refused, then the masquerade in a chain of its own.
  fmap (.kind) installed === [0x10, 0xa00, 0xa02, 0xa00, 0xa03, 0xa03] <> replicate 7 0xa06 <> [0x11]
  fmap (.kind) (forwardingBatch 1 (Just (host False))) === [0x10, 0xa00, 0xa02, 0xa00, 0xa03] <> replicate 6 0xa06 <> [0x11]
  length (forwardingBatch 1 (Just (host True){sheltered = True})) === length installed + 1
  fmap (.kind) (forwardingBatch 1 Nothing) === [0x10, 0xa00, 0xa02, 0x11]
  decodeMessages (foldMap encodeMessage installed) === Right installed

prop_a_rule_reads_back_as_the_kernel_lists_it :: Property
prop_a_rule_reads_back_as_the_kernel_lists_it = property do
  each <-
    forAll $
      Rule
        <$> Gen.word32 Range.linearBounded
        <*> Gen.choice [genNetwork, pure everywhere, Gen.element [Allowed{address = V6 (ByteString.replicate 16 0), prefix = 0}, Allowed{address = V6 (ByteString.pack (0xfe : 0x80 : replicate 14 0)), prefix = 10}]]
        <*> Gen.maybe (Gen.element ["island", "eth0"])
        <*> Gen.maybe (Gen.word32 Range.linearBounded)
        <*> Gen.maybe (Gen.word32 Range.linearBounded)
        <*> Gen.maybe (Gen.word32 (Range.linear 0 128))
  decodeRule (rule each) === Just each

prop_only_what_is_left_out_goes_around_the_exit :: Property
prop_only_what_is_left_out_goes_around_the_exit = property do
  holes <- forAll (Gen.list (Range.linear 0 6) genNetwork)
  local <- forAll Gen.bool
  let outside = holes <> [range | local, range <- networkRanges]
      around = [each.bound | each <- insideRules 7410 (foldMap (`without` outside) [everywhere, everywhereV6]), each.from == Just 254]
  address <- forAll (Gen.choice [genAddress, V6 <$> Gen.bytes (Range.singleton 16), Gen.element [V6 (ByteString.pack (first : 0x80 : replicate 14 1)) | first <- [0xfc, 0xfe, 0xff, 0x20]]])
  any (`within` address) around === any (`within` address) outside
  -- Without a word on IPv6, all of it is unreachable.
  [each.bound | each <- insideRules 7410 [everywhere], each.from == Just 254] === []
