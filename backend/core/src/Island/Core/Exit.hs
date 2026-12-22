-- | What an exit forwards, and the prefixes that carry the internet without what stays outside.
module Island.Core.Exit
  ( Forwarding (..)
  , closed
  , forwardingBatch
  , forwardingTable
  , everywhere
  , without
  , internetBut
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

-- | The same host once it is an exit no more: with nobody a member, nothing goes beyond the island.
closed :: Forwarding -> Forwarding
closed host = host{members = Pool{first = Address maxBound, last = Address 0}}

forwardingTable :: T.Text
forwardingTable = "island-exit"

forwardingBatch :: Word32 -> Maybe Forwarding -> [Message]
forwardingBatch first = tableBatch first forwardingTable . foldMap installed
 where
  installed host =
    [ Chain
        { name = "forward"
        , kind = "filter"
        , hook = forward
        , level = 0
        , rules =
            [astray host, unsolicited host]
              <> [arriving host <> asked host <> beyond host <> [source, equal (bytesOf address), drop'] | address <- host.refused]
              <> fmap (arriving host <>) (private host)
              <> [arriving host <> stranger <> beyond host <> [drop'] | stranger <- strangers host]
              <> [arriving host <> asked host <> beyond host <> [outputInterface, unequal (interfaceName host.interface), drop'] | not host.masquerades]
              <> [[inputInterface, unequal name, outputInterface, equal name, source] <> inside equal host.island <> [drop'] | host.sheltered, let name = interfaceName host.interface]
        }
    , -- The host's own addresses are no more open than its network's, and nothing from the internet is for the host.
      Chain{name = "arriving", kind = "filter", hook = input, level = 0, rules = [astray host, unsolicited host, arriving host <> foldMap ((source :) . inside unequal) (host.island : sharedRanges) <> [drop']] <> fmap (arriving host <>) (private host)}
    ]
      <> [ Chain{name = "leaving", kind = "nat", hook = postrouting, level = 100, rules = [[outputInterface, unequal (interfaceName host.interface)] <> asked host <> beyond host <> [masquerade]]}
         | host.masquerades
         ]
      <> [Chain{name = "sheltering", kind = "filter", hook = postrouting, level = 101, rules = unasked host} | host.sheltered]
  arriving host = [inputInterface, equal (interfaceName host.interface)]
  asked host = [source, atLeast (bytesOf host.members.first), source, atMost (bytesOf host.members.last)]
  strangers host = [[source, atMost (bytesOf (beside (subtract 1) host.members.first))], [source, atLeast (bytesOf (beside (+ 1) host.members.last))]]
  beside step (Address word) = Address (step word)
  beyond host = [destination] <> inside unequal host.island <> translation <> [equal none]
  -- From the internet the exit may only pass on answers, whatever it lets in itself.
  unsolicited host = arriving host <> [source] <> inside unequal host.island <> answering <> [equal none, drop']
  -- The rules that ask for a translation say nothing of a packet without a connection, so none goes beyond the island.
  astray host = arriving host <> [destination] <> inside unequal host.island <> stray <> [unequal none, drop']
  -- After every translation, when what the host sends in its own name, a container's traffic included, has its address,
  -- and the host's own answers from another of its addresses are answers.
  unasked host = [[outputInterface, equal (interfaceName host.interface), source] <> inside unequal host.island <> alien <> [drop'] | alien <- [stray <> [unequal none], answering <> [equal none] <> translation <> [equal none]]]
  private host = [beyond host <> foldMap (\address -> [destination, unequal (bytesOf address)]) host.resolver <> [destination] <> inside equal range <> [drop'] | range <- sharedRanges]
  none = ByteString.replicate 4 0

bytesOf :: Address -> ByteString.ByteString
bytesOf (Address word) = be32 word

inside :: (ByteString.ByteString -> Attribute) -> Allowed -> [Attribute]
inside compared network' = [masked (be32 (if network'.prefix == 0 then 0 else shift maxBound (32 - fromIntegral network'.prefix))), compared (ipBytes (subnetOf network').address)]

-- | The ranges no exit opens: private (RFC 1918), shared (RFC 6598) and link-local.
sharedRanges :: [Allowed]
sharedRanges = [v4 [10, 0, 0, 0] 8, v4 [100, 64, 0, 0] 10, v4 [169, 254, 0, 0] 16, v4 [172, 16, 0, 0] 12, v4 [192, 168, 0, 0] 16]
 where
  v4 bytes prefix = Allowed{address = V4 (ByteString.pack bytes), prefix}

-- | The fewest prefixes that cover the whole of IPv4 but these.
internetBut :: [Allowed] -> [Allowed]
internetBut = without everywhere

-- | All of IPv4.
everywhere :: Allowed
everywhere = Allowed{address = V4 (ByteString.replicate 4 0), prefix = 0}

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
