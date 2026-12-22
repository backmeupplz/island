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
  , Inside (..)
  , insideTables
  , sharedRanges
  ) where

import Data.Bits (setBit, shift, (.&.))
import Data.ByteString qualified as ByteString
import Data.List.Extra (zipFrom)
import Data.Text qualified as T
import Data.Word (Word16, Word32, Word8)
import Island.Core.Address (Address (..), Pool (..))
import Island.Core.Candidate (within)
import Island.Core.Netlink (Attribute, Message)
import Island.Core.Nftables
import Island.Core.Route (Rule (..))
import Island.Core.WireGuard (Allowed (..), IpAddress (..), ipBytes, subnetOf)

{- | What a host does with the internet traffic members send it. Nothing here applies to a packet for the island itself or
of a connection the host translates already, such as a published port's; what else arrives on the island for somewhere
beyond it and is no member's, or comes from beyond it and answers nothing, is dropped.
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
forwardingBatch first = tableBatch ipv4 first "island-exit" . foldMap installed
 where
  installed host =
    [ Chain
        { name = "forward"
        , kind = "filter"
        , hook = forward
        , level = 0
        , rules =
            [unsolicited host]
              <> fmap ((arriving host <> asked host <> beyond host) <>) (refusals host)
              <> [arriving host <> stranger <> beyond host <> [drop'] | stranger <- strangers host]
              <> [arriving host <> asked host <> beyond host <> [outputInterface, unequal (interfaceName host.interface), drop'] | not host.masquerades]
              <> [unasked host | host.sheltered]
        }
    , Chain{name = "arriving", kind = "filter", hook = input, level = 0, rules = [unsolicited host]}
    ]
      <> [ Chain{name = "leaving", kind = "nat", hook = postrouting, level = 100, rules = [[outputInterface, unequal (interfaceName host.interface)] <> asked host <> beyond host <> [masquerade]]}
         | host.masquerades
         ]
  arriving host = [inputInterface, equal (interfaceName host.interface)]
  asked host = [source, atLeast (bytesOf host.members.first), source, atMost (bytesOf host.members.last)]
  strangers host = [[source, atMost (bytesOf (beside (-1) host.members.first))], [source, atLeast (bytesOf (beside 1 host.members.last))]]
  beside step (Address word) = Address (word + step)
  beyond host = [destination] <> inside unequal host.island <> translation <> [equal none]
  -- From the internet the exit may only pass on answers, whatever it lets in itself.
  unsolicited host = arriving host <> [source] <> inside unequal host.island <> answering <> [equal none, drop']
  unasked host =
    [inputInterface, unequal (interfaceName host.interface), outputInterface, equal (interfaceName host.interface)]
      <> translation
      <> [equal none, drop']
  refusals host =
    [[source, equal (bytesOf address), drop'] | address <- host.refused]
      <> [foldMap (\address -> [destination, unequal (bytesOf address)]) host.resolver <> [destination] <> inside equal range <> [drop'] | range <- sharedRanges]
  none = ByteString.replicate 4 0

bytesOf :: Address -> ByteString.ByteString
bytesOf (Address word) = be32 word

inside :: (ByteString.ByteString -> Attribute) -> Allowed -> [Attribute]
inside compared network' = [masked (ByteString.pack [maskOf (fromIntegral network'.prefix - at * 8) | (at, _) <- zipFrom 0 (ByteString.unpack bytes)]), compared bytes]
 where
  bytes = ipBytes (subnetOf network').address
  maskOf left = shift 0xff (8 - max 0 (min 8 left))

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

-- | What a host whose internet goes through an exit keeps inside the island, and what it may still say around it.
data Inside = Inside
  { interface :: T.Text
  , table :: Word32
  -- ^ The routing table that leads into the interface, and the mark of WireGuard's own packets.
  , carried :: [Allowed]
  -- ^ What goes inside. IPv6 goes nowhere, and none of it stays outside unless some prefix here is IPv6.
  , edge :: [(Allowed, Word16)]
  -- ^ The edge's public addresses, open on its enrolment port alone.
  }
  deriving stock (Eq, Show)

leftOut :: Inside -> [Allowed]
leftOut host =
  internetBut host.carried <> case [prefix | prefix@Allowed{address = V6 _} <- host.carried] of
    [] -> []
    prefixes -> without everywhereV6 prefixes

{- | The rules that send everything a host says, but what stays outside and the packets WireGuard marks, to the table, and
make it unreachable when the table has no way for it.
-}
insideRules :: Inside -> [Rule]
insideRules host =
  [around{bound} | bound <- leftOut host]
    <> [around{bound, service = Just port} | (bound, port) <- host.edge]
    <> [around{priority = host.table + 1, unmarked = Just host.table, from = Just host.table}]
    <> [around{priority = host.table + 2, bound, unmarked = Just host.table, from = Nothing} | bound <- [everywhere, everywhereV6]]
 where
  around = Rule{priority = host.table, bound = everywhere, arriving = Nothing, unmarked = Nothing, service = Nothing, from = Just 254, suppressed = Nothing}

{- | The firewall table of each family that holds what the rules cannot: a program that names another interface itself, as
the resolver does for each network's own servers, and everything once another program has removed the rules. Names never
go to the network, whatever else of it stays reachable; only DHCP and IPv6's neighbour discovery always do.
-}
insideTables :: Maybe Inside -> [[Message]]
insideTables host = [maybe (tableGone family 1 name) (tableBatch family 1 name . pure . leaving family) host | family <- [ipv4, ipv6]]
 where
  name = "island-inside"
  leaving family inside' =
    Chain
      { name = "leaving"
      , kind = "filter"
      , hook = output
      , level = 0
      , rules =
          [[outputInterface, equal (interfaceName interface), accept'] | interface <- [inside'.interface, "lo"]]
            <> [marked inside'.table <> [accept']]
            <> [port protocol 53 <> [drop'] | protocol <- [udp, tcp]]
            <> [towards family range <> [accept'] | range <- leftOut inside', familyOf range == family]
            <> [towards family address <> port tcp at <> [accept'] | (address, at) <- inside'.edge, familyOf address == family]
            <> [port udp (if family == ipv6 then 547 else 67) <> [accept']]
            <> [[layer4, equal (ByteString.singleton 58), payload transport 0 1, atLeast (ByteString.singleton 133), atMost (ByteString.singleton 136), accept'] | family == ipv6]
            <> [[drop']]
      }
  towards family range = destinationOf family : inside equal range
  port protocol number = [layer4, equal (ByteString.singleton protocol), payload transport 2 2, equal (be16 number)]
  familyOf range = case range.address of
    V4 _ -> ipv4
    V6 _ -> ipv6
  tcp = 6
  udp = 17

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
