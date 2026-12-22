-- | What an exit forwards, and the prefixes that carry the internet without what stays outside.
module Island.Core.Exit
  ( Forwarding (..)
  , forwardingBatch
  , everywhere
  , without
  , everywhereV6
  , internetBut
  , networkRanges
  , insideRules
  , sharedRanges
  ) where

import Data.Bits (setBit, shift, (.&.))
import Data.ByteString qualified as ByteString
import Data.List.Extra (zipFrom)
import Data.Text qualified as T
import Data.Word (Word32)
import Island.Core.Address (Address (..), Pool (..))
import Island.Core.Candidate (within)
import Island.Core.Netlink (Attribute, Message)
import Island.Core.Nftables
import Island.Core.Route (Rule (..))
import Island.Core.WireGuard (Allowed (..), IpAddress (..), ipBytes, subnetOf)

{- | What a host does with the internet traffic members send it: nothing here applies to a packet for the island itself,
from anything but a member, or of a connection the host translates already, such as a published port's.
-}
data Forwarding = Forwarding
  { interface :: T.Text
  , island :: Allowed
  , members :: Pool
  , refused :: [Address]
  -- ^ Limited members the exit does not name.
  , resolver :: Maybe Address
  -- ^ The one private address the exit opens.
  , masquerades :: Bool
  -- ^ Whether the traffic leaves here, rather than at a machine the hub forwards it to.
  , sheltered :: Bool
  -- ^ Whether nobody else reaches members through here: from a machine's exit the hub takes any address but the island's.
  }
  deriving stock (Eq, Show)

forwardingBatch :: Word32 -> Maybe Forwarding -> [Message]
forwardingBatch first = tableBatch first "island-exit" . foldMap installed
 where
  installed host =
    [ Chain{name = "forward", kind = "filter", hook = forward, level = 0, rules = fmap ((arriving host <> outward host) <>) (refusals host) <> [unasked host | host.sheltered]}
    ]
      <> [ Chain{name = "leaving", kind = "nat", hook = postrouting, level = 100, rules = [[outputInterface, unequal (interfaceName host.interface)] <> outward host <> [masquerade]]}
         | host.masquerades
         ]
  arriving host = [inputInterface, equal (interfaceName host.interface)]
  outward host =
    [source, atLeast (bytesOf host.members.first), source, atMost (bytesOf host.members.last), destination]
      <> inside unequal host.island
      <> translation
      <> [equal (ByteString.replicate 4 0)]
  unasked host =
    [inputInterface, unequal (interfaceName host.interface), outputInterface, equal (interfaceName host.interface)]
      <> translation
      <> [equal (ByteString.replicate 4 0), drop']
  refusals host =
    [[source, equal (bytesOf address), drop'] | address <- host.refused]
      <> [foldMap (\address -> [destination, unequal (bytesOf address)]) host.resolver <> [destination] <> inside equal range <> [drop'] | range <- sharedRanges]

bytesOf :: Address -> ByteString.ByteString
bytesOf (Address word) = be32 word

inside :: (ByteString.ByteString -> Attribute) -> Allowed -> [Attribute]
inside compared network' = [masked (be32 (if network'.prefix == 0 then 0 else shift maxBound (32 - fromIntegral network'.prefix))), compared (ipBytes (subnetOf network').address)]

-- | The ranges no exit opens: private (RFC 1918), shared (RFC 6598) and link-local.
sharedRanges :: [Allowed]
sharedRanges = [v4 [10, 0, 0, 0] 8, v4 [100, 64, 0, 0] 10, v4 [169, 254, 0, 0] 16, v4 [172, 16, 0, 0] 12, v4 [192, 168, 0, 0] 16]
 where
  v4 bytes prefix = Allowed{address = V4 (ByteString.pack bytes), prefix}

{- | What the network a device is on may keep for itself when its owner allows that: the private, link-local and multicast
ranges of both families. Never a public range, whatever the network calls its own.
-}
networkRanges :: [Allowed]
networkRanges =
  [range | range <- sharedRanges, range.address /= V4 (ByteString.pack [100, 64, 0, 0])]
    <> [ Allowed{address = V4 (ByteString.pack [224, 0, 0, 0]), prefix = 4}
       , v6 [0xfc] 7
       , v6 [0xfe, 0x80] 10
       , v6 [0xff] 8
       ]
 where
  v6 bytes prefix = Allowed{address = V6 (ByteString.pack (take 16 (bytes <> repeat 0))), prefix}

{- | The rules that send everything a host says, but what these prefixes leave out and the packets WireGuard marks, to the
table of this number, and make it unreachable when the table has no way for it. The table carries IPv4 alone; IPv6 goes
nowhere, and none of it is left out unless some prefix is IPv6.
-}
insideRules :: Word32 -> [Allowed] -> [Rule]
insideRules table carried =
  [Rule{priority = table, bound, arriving = Nothing, unmarked = Nothing, from = Just 254, suppressed = Nothing} | bound <- internetBut carried <> outsideV6]
    <> [Rule{priority = table + 1, bound = everywhere, arriving = Nothing, unmarked = Just table, from = Just table, suppressed = Nothing}]
    <> [Rule{priority = table + 2, bound, arriving = Nothing, unmarked = Just table, from = Nothing, suppressed = Nothing} | bound <- [everywhere, everywhereV6]]
 where
  outsideV6 = case [prefix | prefix@Allowed{address = V6 _} <- carried] of
    [] -> []
    prefixes -> without everywhereV6 prefixes

-- | The fewest prefixes that cover the whole of IPv4 but these.
internetBut :: [Allowed] -> [Allowed]
internetBut = without everywhere

-- | All of IPv4.
everywhere :: Allowed
everywhere = Allowed{address = V4 (ByteString.replicate 4 0), prefix = 0}

-- | All of IPv6.
everywhereV6 :: Allowed
everywhereV6 = Allowed{address = V6 (ByteString.replicate 16 0), prefix = 0}

-- | The fewest prefixes that cover a network but these.
without :: Allowed -> [Allowed] -> [Allowed]
without network' holes
  | any (`covers` network') holes = []
  | not (any (network' `covers`) holes) = [network']
  | otherwise = foldMap (`without` holes) (halves network')
 where
  covers wide narrow = wide.prefix <= narrow.prefix && within wide narrow.address

halves :: Allowed -> [Allowed]
halves network' = [Allowed{address, prefix = network'.prefix + 1} | address <- [low, high]]
 where
  low = (subnetOf network').address
  high = case low of
    V4 bytes -> V4 (raised bytes)
    V6 bytes -> V6 (raised bytes)
  raised bytes = ByteString.pack [if shift at 3 == network'.prefix .&. 0xf8 then setBit byte (7 - fromIntegral (network'.prefix .&. 7)) else byte | (at, byte) <- zipFrom 0 (ByteString.unpack bytes)]
