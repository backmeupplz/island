module Island.Core.Netlink
  ( Attribute (..)
  , Message (..)
  , Request (..)
  , NetlinkError (..)
  , Reply (..)
  , encodeMessage
  , decodeMessages
  , encodeAttributes
  , decodeAttributes
  , encodeGeneric
  , decodeGeneric
  , reply
  , lookupAttribute
  , requiredAttribute
  , nestedAttribute
  , bytesAttribute
  , stringAttribute
  , word8Attribute
  , word16Attribute
  , word32Attribute
  , asWord16
  , asWord32
  , asInt64
  , asString
  , littleEndian
  , padded
  , requestFlag
  , multiFlag
  , ackFlag
  , dumpFlags
  , createFlag
  , exclusiveFlags
  , replaceFlag
  , familyRequest
  , familyIdentifier
  , controlFamily
  , touched
  ) where

import Data.Bits (shift, (.&.), (.|.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Lazy qualified as Lazy
import Data.Foldable (find)
import Data.Int (Int32, Int64)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word16, Word32, Word8)

data Attribute = Attribute
  { kind :: Word16
  , nested :: Bool
  , payload :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data Message = Message
  { kind :: Word16
  , flags :: Word16
  , sequence :: Word32
  , port :: Word32
  , payload :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data Request = Request
  { command :: Word8
  , version :: Word8
  , attributes :: [Attribute]
  }
  deriving stock (Eq, Show)

data NetlinkError
  = Truncated
  | Refused Int32
  | MissingAttribute Word16
  | NoFamily T.Text
  | NoInterface T.Text
  | NotAKey
  | Unresolved T.Text
  | Unanswered
  | SocketFailed T.Text
  deriving stock (Eq, Show)

data Reply
  = Data Message
  | Acknowledged
  | Done
  | Failed Int32
  deriving stock (Eq, Show)

requestFlag, multiFlag, ackFlag, dumpFlags, createFlag, exclusiveFlags, replaceFlag :: Word16
requestFlag = 0x1
multiFlag = 0x2
ackFlag = 0x4
dumpFlags = 0x300
createFlag = 0x400
exclusiveFlags = 0x600
replaceFlag = 0x100

controlFamily :: Word16
controlFamily = 0x10

headerLength :: Int
headerLength = 16

aligned :: Int -> Int
aligned size = (size + 3) .&. negate 4

padded :: ByteString.ByteString -> ByteString.ByteString
padded bytes = bytes <> ByteString.replicate (aligned (ByteString.length bytes) - ByteString.length bytes) 0

littleEndian :: ByteString.ByteString -> Integer
littleEndian = ByteString.foldr (\byte total -> shift total 8 .|. fromIntegral byte) 0

exactly :: Int -> ByteString.ByteString -> Maybe ByteString.ByteString
exactly size bytes = if ByteString.length bytes >= size then Just (ByteString.take size bytes) else Nothing

build :: Builder.Builder -> ByteString.ByteString
build = Lazy.toStrict . Builder.toLazyByteString

encodeMessage :: Message -> ByteString.ByteString
encodeMessage message =
  build
    ( Builder.word32LE (fromIntegral (headerLength + ByteString.length message.payload))
        <> Builder.word16LE message.kind
        <> Builder.word16LE message.flags
        <> Builder.word32LE message.sequence
        <> Builder.word32LE message.port
        <> Builder.byteString (padded message.payload)
    )

decodeMessages :: ByteString.ByteString -> Either NetlinkError [Message]
decodeMessages bytes
  | ByteString.null bytes = Right []
  | otherwise = do
      header <- maybe (Left Truncated) Right (exactly headerLength bytes)
      let field from width = littleEndian (ByteString.take width (ByteString.drop from header))
          size = fromIntegral (field 0 4)
      if size < headerLength || size > ByteString.length bytes
        then Left Truncated
        else do
          let message =
                Message
                  { kind = fromIntegral (field 4 2)
                  , flags = fromIntegral (field 6 2)
                  , sequence = fromIntegral (field 8 4)
                  , port = fromIntegral (field 12 4)
                  , payload = ByteString.take (size - headerLength) (ByteString.drop headerLength bytes)
                  }
          (message :) <$> decodeMessages (ByteString.drop (aligned size) bytes)

encodeAttributes :: [Attribute] -> ByteString.ByteString
encodeAttributes =
  build . foldMap \attribute ->
    Builder.word16LE (fromIntegral (4 + ByteString.length attribute.payload))
      <> Builder.word16LE (attribute.kind .|. (if attribute.nested then 0x8000 else 0))
      <> Builder.byteString (padded attribute.payload)

decodeAttributes :: ByteString.ByteString -> Either NetlinkError [Attribute]
decodeAttributes bytes
  | ByteString.length bytes < 4 = if ByteString.all (== 0) bytes then Right [] else Left Truncated
  | otherwise = do
      let size = fromIntegral (littleEndian (ByteString.take 2 bytes))
          raw = fromIntegral (littleEndian (ByteString.take 2 (ByteString.drop 2 bytes))) :: Word16
      if size < 4 || size > ByteString.length bytes
        then Left Truncated
        else do
          let attribute = Attribute{kind = raw .&. 0x3fff, nested = raw .&. 0x8000 /= 0, payload = ByteString.take (size - 4) (ByteString.drop 4 bytes)}
          (attribute :) <$> decodeAttributes (ByteString.drop (aligned size) bytes)

encodeGeneric :: Request -> ByteString.ByteString
encodeGeneric message = ByteString.pack [message.command, message.version, 0, 0] <> encodeAttributes message.attributes

decodeGeneric :: ByteString.ByteString -> Either NetlinkError Request
decodeGeneric bytes = do
  header <- maybe (Left Truncated) Right (exactly 4 bytes)
  attributes <- decodeAttributes (ByteString.drop 4 bytes)
  pure Request{command = ByteString.index header 0, version = ByteString.index header 1, attributes}

reply :: Message -> Either NetlinkError Reply
reply message = case message.kind of
  2 -> do
    code <- maybe (Left Truncated) Right (exactly 4 message.payload)
    let errno = fromIntegral (littleEndian code) :: Int32
    pure (if errno == 0 then Acknowledged else Failed (negate errno))
  3 -> Right Done
  _ -> Right (Data message)

lookupAttribute :: Word16 -> [Attribute] -> Maybe Attribute
lookupAttribute wanted = find (\attribute -> attribute.kind == wanted)

requiredAttribute :: Word16 -> [Attribute] -> Either NetlinkError Attribute
requiredAttribute wanted = maybe (Left (MissingAttribute wanted)) Right . lookupAttribute wanted

nestedAttribute :: Word16 -> [Attribute] -> Attribute
nestedAttribute kind children = Attribute{kind, nested = True, payload = encodeAttributes children}

bytesAttribute :: Word16 -> ByteString.ByteString -> Attribute
bytesAttribute kind payload = Attribute{kind, nested = False, payload}

stringAttribute :: Word16 -> T.Text -> Attribute
stringAttribute kind text = bytesAttribute kind (TE.encodeUtf8 text <> ByteString.singleton 0)

word8Attribute :: Word16 -> Word8 -> Attribute
word8Attribute kind = bytesAttribute kind . ByteString.singleton

word16Attribute :: Word16 -> Word16 -> Attribute
word16Attribute kind = bytesAttribute kind . build . Builder.word16LE

word32Attribute :: Word16 -> Word32 -> Attribute
word32Attribute kind = bytesAttribute kind . build . Builder.word32LE

asWord16 :: Attribute -> Either NetlinkError Word16
asWord16 attribute = maybe (Left Truncated) (Right . fromIntegral . littleEndian) (exactly 2 attribute.payload)

asWord32 :: Attribute -> Either NetlinkError Word32
asWord32 attribute = maybe (Left Truncated) (Right . fromIntegral . littleEndian) (exactly 4 attribute.payload)

asInt64 :: ByteString.ByteString -> Either NetlinkError Int64
asInt64 bytes = maybe (Left Truncated) (Right . fromIntegral . littleEndian) (exactly 8 bytes)

asString :: Attribute -> T.Text
asString attribute = TE.decodeUtf8Lenient (ByteString.takeWhile (/= 0) attribute.payload)

familyRequest :: T.Text -> Request
familyRequest name = Request{command = 3, version = 1, attributes = [stringAttribute 2 name]}

familyIdentifier :: T.Text -> Request -> Either NetlinkError Word16
familyIdentifier name message = either (const (Left (NoFamily name))) asWord16 (requiredAttribute 1 message.attributes)

-- | The interface a link or address announcement is about: both ifinfomsg and ifaddrmsg keep its index at byte 4.
touched :: Message -> Maybe Word32
touched message
  | message.kind `elem` [16, 17, 20, 21] && ByteString.length message.payload >= 8 = Just (fromIntegral (littleEndian (ByteString.take 4 (ByteString.drop 4 message.payload))))
  | otherwise = Nothing
