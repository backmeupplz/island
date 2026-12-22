-- | The few nftables expressions island's own tables are written in, as the netlink messages that install a table whole.
module Island.Core.Nftables
  ( Chain (..)
  , tableBatch
  , tableGone
  , ipv4
  , ipv6
  , tableKind
  , tableRequest
  , prerouting
  , input
  , forward
  , output
  , postrouting
  , inputInterface
  , outputInterface
  , source
  , destination
  , destinationOf
  , marked
  , layer4
  , translation
  , answering
  , stray
  , payload
  , network
  , transport
  , equal
  , unequal
  , atLeast
  , atMost
  , masked
  , drop'
  , accept'
  , masquerade
  , interfaceName
  , be16
  , be32
  ) where

import Data.Bits (shift, (.&.), (.|.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Lazy qualified as Lazy
import Data.Int (Int32)
import Data.List.Extra (zipWithFrom)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word16, Word32, Word8)
import Island.Core.Netlink (Attribute, Message (..), ackFlag, bytesAttribute, createFlag, nestedAttribute, requestFlag, stringAttribute)
import Island.Core.Netlink qualified as Netlink

-- | A base chain whose policy is to accept: its kind (filter or nat), its hook and priority, and its rules in order.
data Chain = Chain
  { name :: T.Text
  , kind :: T.Text
  , hook :: Word32
  , level :: Int32
  , rules :: [[Attribute]]
  }
  deriving stock (Eq, Show)

prerouting, input, forward, output, postrouting :: Word32
prerouting = 0
input = 1
forward = 2
output = 3
postrouting = 4

build :: Builder.Builder -> ByteString.ByteString
build = Lazy.toStrict . Builder.toLazyByteString

be32 :: Word32 -> ByteString.ByteString
be32 = build . Builder.word32BE

be16 :: Word16 -> ByteString.ByteString
be16 = build . Builder.word16BE

word32 :: Word16 -> Word32 -> Attribute
word32 kind = bytesAttribute kind . be32

subsystem :: Word16
subsystem = 10

-- | The families a table is of.
ipv4, ipv6 :: Word8
ipv4 = 2
ipv6 = 10

header :: Word8 -> Word16 -> ByteString.ByteString
header family resource = build (Builder.word8 family <> Builder.word8 0 <> Builder.word16BE resource)

message :: Word8 -> Word16 -> Word16 -> [Attribute] -> (Word16, Word16, ByteString.ByteString)
message family command flags attributes = (shift subsystem 8 .|. command, flags, header family 0 <> Netlink.encodeAttributes attributes)

expression :: T.Text -> [Attribute] -> Attribute
expression name attributes = nestedAttribute 1 [stringAttribute 1 name, nestedAttribute 2 attributes]

register :: Word32
register = 1

meta :: Word32 -> Attribute
meta key = expression "meta" [word32 1 register, word32 2 key]

inputInterface, outputInterface :: Attribute
inputInterface = meta 6
outputInterface = meta 7

source, destination :: Attribute
source = payload network 12 4
destination = payload network 16 4

-- | Loads the destination address of a packet of this family.
destinationOf :: Word8 -> Attribute
destinationOf family = if family == ipv6 then payload network 24 16 else destination

-- | Compares the packet's mark.
marked :: Word32 -> [Attribute]
marked mark = [meta 3, equal (build (Builder.word32LE mark))]

-- | Loads the protocol the packet carries, after any IPv6 extension headers.
layer4 :: Attribute
layer4 = meta 16

-- | Loads whether address translation, either way, has a hand in the packet's connection (IPS_NAT_MASK): zero when not.
translation :: [Attribute]
translation = [expression "ct" [word32 1 register, word32 2 2], masked (build (Builder.word32LE 0x30))]

{- | Loads whether the packet answers, or belongs with, a connection the host has already let through, and whether it is
of no connection the host can tell (invalid or untracked, where translation loads nothing and ends its rule): zero when
not.
-}
answering, stray :: [Attribute]
answering = state 0x06
stray = state 0x41

state :: Word32 -> [Attribute]
state bits = [expression "ct" [word32 1 register, word32 2 0], masked (build (Builder.word32LE bits))]

payload :: Word32 -> Word32 -> Word32 -> Attribute
payload base offset size = expression "payload" [word32 1 register, word32 2 base, word32 3 offset, word32 4 size]

compare' :: Word32 -> ByteString.ByteString -> Attribute
compare' operation bytes = expression "cmp" [word32 1 register, word32 2 operation, nestedAttribute 3 [bytesAttribute 1 bytes]]

equal, unequal, atMost, atLeast :: ByteString.ByteString -> Attribute
equal = compare' 0
unequal = compare' 1
atMost = compare' 3
atLeast = compare' 5

masked :: ByteString.ByteString -> Attribute
masked mask =
  expression "bitwise" [word32 1 register, word32 2 register, word32 3 (fromIntegral (ByteString.length mask)), nestedAttribute 4 [bytesAttribute 1 mask], nestedAttribute 5 [bytesAttribute 1 (ByteString.map (const 0) mask)]]

drop', accept' :: Attribute
drop' = verdict 0
accept' = verdict 1

verdict :: Word32 -> Attribute
verdict code = expression "immediate" [word32 1 0, nestedAttribute 2 [nestedAttribute 2 [word32 1 code]]]

masquerade :: Attribute
masquerade = expression "masq" []

network, transport :: Word32
network = 1
transport = 2

interfaceName :: T.Text -> ByteString.ByteString
interfaceName name = let bytes = ByteString.take 15 (TE.encodeUtf8 name) in bytes <> ByteString.replicate (16 - ByteString.length bytes) 0

-- | Asks whether a table is there, which the kernel refuses with ENOENT when it is not.
tableKind :: Word16
tableKind = shift subsystem 8 .|. 1

tableRequest :: Word8 -> T.Text -> ByteString.ByteString
tableRequest family table = header family 0 <> Netlink.encodeAttributes [stringAttribute 1 table]

-- | One transaction that leaves the table with exactly these chains, or gone when there are none.
tableBatch :: Word8 -> Word32 -> T.Text -> [Chain] -> [Message]
tableBatch family first table chains =
  transaction first $
    [ message family 0 createFlag [stringAttribute 1 table]
    , message family 2 0 [stringAttribute 1 table]
    ]
      <> [message family 0 createFlag [stringAttribute 1 table] | not (null chains)]
      <> fmap based chains
      <> [message family 6 (createFlag .|. 0x800) [stringAttribute 1 table, stringAttribute 2 chain.name, nestedAttribute 4 expressions] | chain <- chains, expressions <- chain.rules]
 where
  based chain =
    message
      family
      3
      createFlag
      [ stringAttribute 1 table
      , stringAttribute 3 chain.name
      , nestedAttribute 4 [word32 1 chain.hook, word32 2 (fromIntegral chain.level)]
      , word32 5 1
      , stringAttribute 7 chain.kind
      ]

-- | One transaction that removes the table, and that the kernel refuses when there is none.
tableGone :: Word8 -> Word32 -> T.Text -> [Message]
tableGone family first table = transaction first [message family 2 0 [stringAttribute 1 table]]

transaction :: Word32 -> [(Word16, Word16, ByteString.ByteString)] -> [Message]
transaction first messages = zipWithFrom numbered first ([(0x10, 0, header 0 subsystem)] <> messages <> [(0x11, 0, header 0 subsystem)])
 where
  numbered number (kind, flags, body) =
    Message
      { kind
      , flags = requestFlag .|. (if kind .&. 0xff00 == 0 then 0 else ackFlag) .|. flags
      , sequence = number
      , port = 0
      , payload = body
      }
