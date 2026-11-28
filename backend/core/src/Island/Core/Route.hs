module Island.Core.Route
  ( newLink
  , linkUp
  , newAddress
  , replaceRoute
  , linkKind
  , addressKind
  , routeKind
  ) where

import Data.ByteString qualified as ByteString
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Lazy qualified as Lazy
import Data.Text qualified as T
import Data.Word (Word16, Word32)
import Island.Core.Netlink (bytesAttribute, encodeAttributes, nestedAttribute, stringAttribute, word32Attribute)
import Island.Core.WireGuard (Allowed (..), IpAddress (..), ipBytes, subnetOf)

linkKind, addressKind, routeKind :: Word16
linkKind = 16
addressKind = 20
routeKind = 24

build :: Builder.Builder -> ByteString.ByteString
build = Lazy.toStrict . Builder.toLazyByteString

linkHeader :: Word32 -> Word32 -> Word32 -> ByteString.ByteString
linkHeader index flags change =
  build (Builder.word8 0 <> Builder.word8 0 <> Builder.word16LE 0 <> Builder.word32LE index <> Builder.word32LE flags <> Builder.word32LE change)

newLink :: T.Text -> ByteString.ByteString
newLink name = linkHeader 0 0 0 <> encodeAttributes [stringAttribute 3 name, nestedAttribute 18 [stringAttribute 1 "wireguard"]]

linkUp :: Word32 -> ByteString.ByteString
linkUp index = linkHeader index 1 1

family :: IpAddress -> Builder.Builder
family = \case
  V4 _ -> Builder.word8 2
  V6 _ -> Builder.word8 10

newAddress :: Word32 -> Allowed -> ByteString.ByteString
newAddress index entry =
  build (family entry.address <> Builder.word8 entry.prefix <> Builder.word8 0 <> Builder.word8 0 <> Builder.word32LE index)
    <> encodeAttributes [bytesAttribute 2 (ipBytes entry.address), bytesAttribute 1 (ipBytes entry.address)]

replaceRoute :: Word32 -> Allowed -> ByteString.ByteString
replaceRoute index entry =
  build (family entry.address <> Builder.word8 entry.prefix <> Builder.word8 0 <> Builder.word8 0 <> Builder.word8 254 <> Builder.word8 3 <> Builder.word8 253 <> Builder.word8 1 <> Builder.word32LE 0)
    <> encodeAttributes [bytesAttribute 1 (ipBytes (subnetOf entry).address), word32Attribute 4 index]
