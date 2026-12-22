module Island.Core.Route
  ( newLink
  , linkUp
  , newAddress
  , replaceRoute
  , deleteLink
  , Rule (..)
  , rule
  , decodeRule
  , tableRoute
  , dumpRequest
  , decodeAddress
  , decodeRoute
  , RouteEntry (..)
  , linkKind
  , addressKind
  , routeKind
  , deleteLinkKind
  , deleteAddressKind
  , dumpAddressKind
  , deleteRouteKind
  , dumpRouteKind
  , ruleKind
  , deleteRuleKind
  , dumpRuleKind
  ) where

import Control.Applicative ((<|>))
import Control.Monad (mfilter)
import Data.Bits ((.&.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Lazy qualified as Lazy
import Data.Either.Extra (eitherToMaybe)
import Data.Maybe (isJust)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word16, Word32, Word8)
import Island.Core.Netlink (Attribute (..), asWord16, asWord32, bytesAttribute, decodeAttributes, encodeAttributes, lookupAttribute, nestedAttribute, stringAttribute, word32Attribute, word8Attribute)
import Island.Core.WireGuard (Allowed (..), IpAddress (..), ipBytes, ipFromBytes, subnetOf)

linkKind, addressKind, routeKind, deleteLinkKind, deleteAddressKind, dumpAddressKind, deleteRouteKind, dumpRouteKind, ruleKind, deleteRuleKind, dumpRuleKind :: Word16
linkKind = 16
deleteLinkKind = 17
addressKind = 20
deleteAddressKind = 21
dumpAddressKind = 22
routeKind = 24
deleteRouteKind = 25
dumpRouteKind = 26
ruleKind = 32
deleteRuleKind = 33
dumpRuleKind = 34

data RouteEntry = RouteEntry
  { index :: Word32
  , protocol :: Word8
  , table :: Word8
  , destination :: Allowed
  }
  deriving stock (Eq, Show)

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

-- | A routing rule: which packets it takes, and the table that routes them.
data Rule = Rule
  { priority :: Word32
  , bound :: Allowed
  -- ^ The destinations it takes, a network of length 0 for its whole family.
  , arriving :: Maybe T.Text
  -- ^ Only packets that arrive on this interface.
  , unmarked :: Maybe Word32
  -- ^ Only packets without this mark.
  , service :: Maybe Word16
  -- ^ Only TCP to this port.
  , from :: Maybe Word32
  -- ^ Without a table its packets are unreachable.
  , suppressed :: Maybe Word32
  -- ^ Ignores the table's routes with a prefix this long or shorter: 0 leaves its default route out.
  }
  deriving stock (Eq, Show)

rule :: Rule -> ByteString.ByteString
rule each =
  build (family each.bound.address <> Builder.word8 each.bound.prefix <> Builder.word8 0 <> Builder.word8 0 <> Builder.word8 0 <> Builder.word8 0 <> Builder.word8 0 <> Builder.word8 (if isJust each.from then 1 else 7) <> Builder.word32LE (if isJust each.unmarked then 2 else 0))
    <> encodeAttributes
      ( [bytesAttribute 1 (ipBytes (subnetOf each.bound).address) | each.bound.prefix > 0]
          <> foldMap (pure . stringAttribute 3) each.arriving
          <> [word32Attribute 6 each.priority]
          <> foldMap (\mark -> [word32Attribute 10 mark, word32Attribute 16 maxBound]) each.unmarked
          <> foldMap (\port -> [word8Attribute 22 6, bytesAttribute 24 (build (Builder.word16LE port <> Builder.word16LE port))]) each.service
          <> foldMap (pure . word32Attribute 15) each.from
          <> foldMap (pure . word32Attribute 14) each.suppressed
      )

-- | A rule as the kernel lists it.
decodeRule :: ByteString.ByteString -> Maybe Rule
decodeRule bytes
  | ByteString.length bytes < 12 = Nothing
  | otherwise = do
      attributes <- eitherToMaybe (decodeAttributes (ByteString.drop 12 bytes))
      let number kind = lookupAttribute kind attributes >>= eitherToMaybe . asWord32
          size = if ByteString.index bytes 0 == 10 then 16 else 4
      address <- ipFromBytes (maybe (ByteString.replicate size 0) (.payload) (lookupAttribute 1 attributes))
      priority <- number 6
      pure
        Rule
          { priority
          , bound = Allowed{address, prefix = ByteString.index bytes 1}
          , arriving = TE.decodeUtf8Lenient . ByteString.takeWhile (/= 0) . (.payload) <$> lookupAttribute 3 attributes
          , unmarked = if ByteString.index bytes 8 .&. 2 /= 0 then number 10 else Nothing
          , service = do
              range <- lookupAttribute 24 attributes
              eitherToMaybe (asWord16 range{payload = ByteString.take 2 range.payload})
          , from = if ByteString.index bytes 7 == 1 then number 15 else Nothing
          , suppressed = mfilter (/= maxBound) (number 14)
          }

-- | An IPv4 default route out of an interface, in a table of its own.
tableRoute :: Word32 -> Word32 -> ByteString.ByteString
tableRoute table index =
  build (Builder.word8 2 <> Builder.word8 0 <> Builder.word8 0 <> Builder.word8 0 <> Builder.word8 0 <> Builder.word8 3 <> Builder.word8 253 <> Builder.word8 1 <> Builder.word32LE 0)
    <> encodeAttributes [word32Attribute 15 table, word32Attribute 4 index]

deleteLink :: Word32 -> ByteString.ByteString
deleteLink index = linkHeader index 0 0

dumpRequest :: ByteString.ByteString
dumpRequest = build (Builder.word8 0 <> Builder.word8 0 <> Builder.word16LE 0 <> Builder.word32LE 0 <> Builder.word32LE 0 <> Builder.word32LE 0)

littleWord32 :: ByteString.ByteString -> Word32
littleWord32 = ByteString.foldr (\byte total -> total * 256 + fromIntegral byte) 0

decodeAddress :: ByteString.ByteString -> Maybe (Word32, Allowed)
decodeAddress bytes
  | ByteString.length bytes < 8 = Nothing
  | otherwise = do
      attributes <- eitherToMaybe (decodeAttributes (ByteString.drop 8 bytes))
      found <- lookupAttribute 2 attributes <|> lookupAttribute 1 attributes
      address <- ipFromBytes found.payload
      pure (littleWord32 (ByteString.take 4 (ByteString.drop 4 bytes)), Allowed{address, prefix = ByteString.index bytes 1})

decodeRoute :: ByteString.ByteString -> Maybe RouteEntry
decodeRoute bytes
  | ByteString.length bytes < 12 = Nothing
  | otherwise = do
      attributes <- eitherToMaybe (decodeAttributes (ByteString.drop 12 bytes))
      index <- lookupAttribute 4 attributes >>= eitherToMaybe . asWord32
      let kind = ByteString.index bytes 0
          size = if kind == 10 then 16 else 4
          destination = maybe (ByteString.replicate size 0) (.payload) (lookupAttribute 1 attributes)
      address <- if kind == 2 || kind == 10 then ipFromBytes destination else Nothing
      pure RouteEntry{index, protocol = ByteString.index bytes 5, table = ByteString.index bytes 4, destination = Allowed{address, prefix = ByteString.index bytes 1}}
