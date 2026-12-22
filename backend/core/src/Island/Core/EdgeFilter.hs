module Island.Core.EdgeFilter
  ( EdgeRule (..)
  , servicePort
  , shellPort
  , parseEdge
  , filterBatch
  , tableName
  ) where

import Data.ByteString qualified as ByteString
import Data.Text qualified as T
import Data.Text.Read qualified as Read
import Data.Word (Word16, Word32)
import Island.Core.Address (Address (..), parseAddress)
import Island.Core.Netlink (Attribute, Message)
import Island.Core.Nftables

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

rules :: T.Text -> EdgeRule -> ([[Attribute]], [[Attribute]])
rules interface rule =
  ( fmap
      (inbound <>)
      [ [protocol, unequal tcp, drop']
      , [fragment, masked (be16 0x1fff), unequal (be16 0), drop']
      , [payload transport 0 2, unequal (be16 rule.port), unequal (be16 shellPort), drop']
      , [payload transport 13 1, masked (ByteString.singleton 0x12), equal (ByteString.singleton 0x02), drop']
      ]
  , fmap
      (outbound <>)
      [ [protocol, unequal tcp, drop']
      , [fragment, masked (be16 0x1fff), unequal (be16 0), drop']
      , [payload transport 2 2, unequal (be16 rule.port), unequal (be16 shellPort), drop']
      ]
  )
 where
  tcp = ByteString.singleton 6
  edge = be32 rule.address
  protocol = payload network 9 1
  fragment = payload network 6 2
  inbound = [inputInterface, equal (interfaceName interface), source, equal edge]
  outbound = [outputInterface, equal (interfaceName interface), destination, equal edge]

filterBatch :: Word32 -> T.Text -> Maybe EdgeRule -> [Message]
filterBatch first interface = tableBatch ipv4 first tableName . foldMap installed
 where
  installed edge =
    let (inbound, outbound) = rules interface edge
     in [ Chain{name = "inbound", kind = "filter", hook = prerouting, level = -300, rules = inbound}
        , Chain{name = "outbound", kind = "filter", hook = postrouting, level = 0, rules = outbound}
        ]
