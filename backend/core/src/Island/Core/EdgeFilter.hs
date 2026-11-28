module Island.Core.EdgeFilter
  ( EdgeRule (..)
  , servicePort
  , shellPort
  , parseEdge
  , filterBatch
  , tableName
  ) where

import Data.Bits (shift, (.&.), (.|.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Lazy qualified as Lazy
import Data.Int (Int32)
import Data.List.Extra (zipWithFrom)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Read qualified as Read
import Data.Word (Word16, Word32, Word8)
import Island.Core.Address (Address (..), parseAddress)
import Island.Core.Netlink (Attribute, Message (..), ackFlag, bytesAttribute, createFlag, nestedAttribute, requestFlag, stringAttribute)
import Island.Core.Netlink qualified as Netlink

data EdgeRule = EdgeRule
  { address :: Word32
  , port :: Word16
  }
  deriving stock (Eq, Show)

servicePort :: Word16
servicePort = 7400

shellPort :: Word16
shellPort = 22

tableName :: T.Text
tableName = "island"

parseEdge :: T.Text -> Either T.Text (Maybe EdgeRule)
parseEdge text
  | T.null text = Right Nothing
  | otherwise = do
      (host, port) <- case T.breakOnEnd ":" text of
        ("", _) -> Right (text, servicePort)
        (withColon, number) -> case Read.decimal number of
          Right (parsed, "") | parsed > 0, parsed <= (65535 :: Integer) -> Right (T.dropEnd 1 withColon, fromIntegral parsed)
          _ -> Left text
      case parseAddress host of
        Just (Address address) | address /= 0 -> Right (Just EdgeRule{address, port})
        _ -> Left text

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

ipv4 :: Word8
ipv4 = 2

header :: Word8 -> Word16 -> ByteString.ByteString
header family resource = build (Builder.word8 family <> Builder.word8 0 <> Builder.word16BE resource)

message :: Word16 -> Word16 -> [Attribute] -> (Word16, Word16, ByteString.ByteString)
message command flags attributes = (shift subsystem 8 .|. command, flags, header ipv4 0 <> Netlink.encodeAttributes attributes)

expression :: T.Text -> [Attribute] -> Attribute
expression name attributes = nestedAttribute 1 [stringAttribute 1 name, nestedAttribute 2 attributes]

register :: Word32
register = 1

meta :: Word32 -> Attribute
meta key = expression "meta" [word32 1 register, word32 2 key]

payload :: Word32 -> Word32 -> Word32 -> Attribute
payload base offset size = expression "payload" [word32 1 register, word32 2 base, word32 3 offset, word32 4 size]

compare' :: Word32 -> ByteString.ByteString -> Attribute
compare' operation bytes = expression "cmp" [word32 1 register, word32 2 operation, nestedAttribute 3 [bytesAttribute 1 bytes]]

equal, unequal :: ByteString.ByteString -> Attribute
equal = compare' 0
unequal = compare' 1

masked :: ByteString.ByteString -> Attribute
masked mask =
  expression "bitwise" [word32 1 register, word32 2 register, word32 3 (fromIntegral (ByteString.length mask)), nestedAttribute 4 [bytesAttribute 1 mask], nestedAttribute 5 [bytesAttribute 1 (ByteString.map (const 0) mask)]]

drop' :: Attribute
drop' = expression "immediate" [word32 1 0, nestedAttribute 2 [nestedAttribute 2 [word32 1 0]]]

network, transport :: Word32
network = 1
transport = 2

interfaceName :: T.Text -> ByteString.ByteString
interfaceName name = let bytes = ByteString.take 15 (TE.encodeUtf8 name) in bytes <> ByteString.replicate (16 - ByteString.length bytes) 0

rules :: T.Text -> EdgeRule -> [(T.Text, [Attribute])]
rules interface rule =
  [ ("inbound", inbound <> [payload network 9 1, unequal tcp, drop'])
  , ("inbound", inbound <> [payload network 6 2, masked (be16 0x1fff), unequal (be16 0), drop'])
  , ("inbound", inbound <> [payload transport 0 2, unequal (be16 rule.port), unequal (be16 shellPort), drop'])
  , ("inbound", inbound <> [payload transport 13 1, masked (ByteString.singleton 0x12), equal (ByteString.singleton 0x02), drop'])
  , ("outbound", outbound <> [payload network 9 1, unequal tcp, drop'])
  , ("outbound", outbound <> [payload network 6 2, masked (be16 0x1fff), unequal (be16 0), drop'])
  , ("outbound", outbound <> [payload transport 2 2, unequal (be16 rule.port), unequal (be16 shellPort), drop'])
  ]
 where
  tcp = ByteString.singleton 6
  edge = be32 rule.address
  inbound = [meta 6, equal (interfaceName interface), payload network 12 4, equal edge]
  outbound = [meta 7, equal (interfaceName interface), payload network 16 4, equal edge]

priority :: Int32 -> Word32
priority = fromIntegral

chain :: T.Text -> Word32 -> Int32 -> (Word16, Word16, ByteString.ByteString)
chain name hook level =
  message
    3
    createFlag
    [ stringAttribute 1 tableName
    , stringAttribute 3 name
    , nestedAttribute 4 [word32 1 hook, word32 2 (priority level)]
    , word32 5 1
    , stringAttribute 7 "filter"
    ]

filterBatch :: Word32 -> T.Text -> Maybe EdgeRule -> [Message]
filterBatch first interface rule =
  zipWithFrom numbered first $
    [(0x10, 0, header 0 subsystem)]
      <> [ message 0 createFlag [stringAttribute 1 tableName]
         , message 2 0 [stringAttribute 1 tableName]
         ]
      <> foldMap installed rule
      <> [(0x11, 0, header 0 subsystem)]
 where
  installed edge =
    [ message 0 createFlag [stringAttribute 1 tableName]
    , chain "inbound" 0 (-300)
    , chain "outbound" 4 0
    ]
      <> [message 6 (createFlag .|. 0x800) [stringAttribute 1 tableName, stringAttribute 2 name, nestedAttribute 4 expressions] | (name, expressions) <- rules interface edge]
  numbered number (kind, flags, body) =
    Message
      { kind
      , flags = requestFlag .|. (if kind .&. 0xff00 == 0 then 0 else ackFlag) .|. flags
      , sequence = number
      , port = 0
      , payload = body
      }
