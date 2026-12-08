module Island.Server.Tunneld.Message
  ( Request (..)
  , Reply (..)
  , Pair (..)
  , Bytes (..)
  , Problem (..)
  , FrameError (..)
  , frameLimit
  , frame
  , frameLength
  , encodeRequest
  , decodeRequest
  , encodeReply
  , decodeReply
  , problemCode
  , Pushed (..)
  , encodePushed
  , decodePushed
  ) where

import Data.Aeson (FromJSON (..), Object, ToJSON (..), Value, object, withObject, withText, (.:), (.:?), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.Types (Parser, parseEither)
import Data.Bits (shift, (.|.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Builder qualified as Builder
import Data.ByteString.Lazy qualified as Lazy
import Data.Either.Extra (mapLeft)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)
import Island.Core.Enum (enumerate)

newtype Bytes = Bytes ByteString.ByteString
  deriving stock (Eq, Show)

instance ToJSON Bytes where
  toJSON (Bytes bytes) = toJSON (TE.decodeUtf8 (Base64.encode bytes))

instance FromJSON Bytes where
  parseJSON = withText "base64" (either fail (pure . Bytes) . Base64.decode . TE.encodeUtf8)

data Pair = Pair
  { ed25519 :: Bytes
  , mlDsa :: Bytes
  }
  deriving stock (Eq, Show)

data Request
  = Apply T.Text (Maybe T.Text)
  | Down
  | Running
  | Handshakes
  | KeyPair
  | PublicKey T.Text
  | Agree T.Text T.Text
  | KemKeyPair
  | KemEncapsulate Bytes
  | KemDecapsulate Word64 Bytes
  | LockPublic
  | LockCreate
  | LockSign Bytes T.Text
  | LockVerify Pair Bytes Pair
  | SeedsPublic Bytes
  | SeedsSign Bytes Bytes
  | SecretRead T.Text
  | SecretWrite T.Text T.Text
  | SecretDelete T.Text
  | Wanted
  | SetWanted Bool
  | State
  | Log T.Text T.Text Bool
  | ReadLog
  | LastError
  | Watch
  deriving stock (Eq, Show)

data Problem
  = TunnelProblem
  | KemProblem
  | LockProblem
  | NoLock
  | Cancelled
  | BadRequest
  deriving stock (Eq, Show, Enum, Bounded)

data Reply
  = Done
  | Digest (Maybe T.Text)
  | Seen (Map.Map T.Text Integer)
  | Made T.Text T.Text
  | Public T.Text
  | Shared Bytes
  | KemMade Word64 Bytes
  | Sealed Bytes Bytes
  | Secret Bytes
  | Lock (Maybe Pair)
  | Signed Pair
  | Valid Bool
  | Kept (Maybe T.Text)
  | Started Bool
  | Choice Bool
  | Shown T.Text
  | Logged T.Text
  | Missed (Maybe T.Text)
  | Watching
  | Failed Problem T.Text
  deriving stock (Eq, Show)

data FrameError
  = TooLong Int
  | ShortHeader
  deriving stock (Eq, Show)

frameLimit :: Int
frameLimit = 8_388_608

frame :: Lazy.ByteString -> Lazy.ByteString
frame body = Builder.toLazyByteString (Builder.word32BE (fromIntegral (Lazy.length body)) <> Builder.lazyByteString body)

frameLength :: ByteString.ByteString -> Either FrameError Int
frameLength header
  | ByteString.length header /= 4 = Left ShortHeader
  | size > frameLimit = Left (TooLong size)
  | otherwise = Right size
 where
  size = ByteString.foldl' (\total byte -> shift total 8 .|. fromIntegral byte) 0 header

problemCode :: Problem -> T.Text
problemCode = \case
  TunnelProblem -> "tunnel"
  KemProblem -> "kem"
  LockProblem -> "lock"
  NoLock -> "nolock"
  Cancelled -> "cancelled"
  BadRequest -> "request"

pairFields :: T.Text -> T.Text -> Pair -> [(Aeson.Key, Value)]
pairFields edName dsaName pair = [Key.fromText edName .= pair.ed25519, Key.fromText dsaName .= pair.mlDsa]

pairFrom :: Object -> Aeson.Key -> Aeson.Key -> Parser Pair
pairFrom fields edName dsaName = Pair <$> fields .: edName <*> fields .: dsaName

call :: T.Text -> [(Aeson.Key, Value)] -> Value
call name fields = object (("call" .= name) : fields)

encodeRequest :: Request -> Lazy.ByteString
encodeRequest =
  Aeson.encode . \case
    Apply config edge -> call "apply" ["config" .= config, "edge" .= edge]
    Down -> call "down" []
    Running -> call "running" []
    Handshakes -> call "handshakes" []
    KeyPair -> call "keyPair" []
    PublicKey private -> call "publicKey" ["private" .= private]
    Agree private peer -> call "x25519" ["private" .= private, "peer" .= peer]
    KemKeyPair -> call "kemKeyPair" []
    KemEncapsulate public -> call "kemEncapsulate" ["public" .= public]
    KemDecapsulate handle ciphertext -> call "kemDecapsulate" ["handle" .= handle, "ciphertext" .= ciphertext]
    LockPublic -> call "lockPublic" []
    LockCreate -> call "lockCreate" []
    LockSign message reason -> call "lockSign" ["message" .= message, "reason" .= reason]
    LockVerify public message signature ->
      call "lockVerify" (pairFields "ed25519Public" "mlDsaPublic" public <> ["message" .= message] <> pairFields "ed25519Signature" "mlDsaSignature" signature)
    SeedsPublic seeds -> call "lockPublicFromSeeds" ["seeds" .= seeds]
    SeedsSign seeds message -> call "lockSignWithSeeds" ["seeds" .= seeds, "message" .= message]
    SecretRead key -> call "secretRead" ["key" .= key]
    SecretWrite key value -> call "secretWrite" ["key" .= key, "value" .= value]
    SecretDelete key -> call "secretDelete" ["key" .= key]
    Wanted -> call "wanted" []
    SetWanted on -> call "setWanted" ["on" .= on]
    State -> call "state" []
    Log category message failed -> call "log" ["category" .= category, "message" .= message, "error" .= failed]
    ReadLog -> call "readLog" []
    LastError -> call "lastError" []
    Watch -> call "watch" []

decodeRequest :: Lazy.ByteString -> Either T.Text Request
decodeRequest body = mapLeft T.pack (Aeson.eitherDecode body >>= parseEither parser)
 where
  parser = withObject "request" \fields ->
    fields .: "call" >>= \case
      "apply" -> Apply <$> fields .: "config" <*> fields .:? "edge"
      "down" -> pure Down
      "running" -> pure Running
      "handshakes" -> pure Handshakes
      "keyPair" -> pure KeyPair
      "publicKey" -> PublicKey <$> fields .: "private"
      "x25519" -> Agree <$> fields .: "private" <*> fields .: "peer"
      "kemKeyPair" -> pure KemKeyPair
      "kemEncapsulate" -> KemEncapsulate <$> fields .: "public"
      "kemDecapsulate" -> KemDecapsulate <$> fields .: "handle" <*> fields .: "ciphertext"
      "lockPublic" -> pure LockPublic
      "lockCreate" -> pure LockCreate
      "lockSign" -> LockSign <$> fields .: "message" <*> fields .: "reason"
      "lockVerify" -> LockVerify <$> pairFrom fields "ed25519Public" "mlDsaPublic" <*> fields .: "message" <*> pairFrom fields "ed25519Signature" "mlDsaSignature"
      "lockPublicFromSeeds" -> SeedsPublic <$> fields .: "seeds"
      "lockSignWithSeeds" -> SeedsSign <$> fields .: "seeds" <*> fields .: "message"
      "secretRead" -> SecretRead <$> fields .: "key"
      "secretWrite" -> SecretWrite <$> fields .: "key" <*> fields .: "value"
      "secretDelete" -> SecretDelete <$> fields .: "key"
      "wanted" -> pure Wanted
      "setWanted" -> SetWanted <$> fields .: "on"
      "state" -> pure State
      "log" -> Log <$> fields .: "category" <*> fields .: "message" <*> (fromMaybe False <$> fields .:? "error")
      "readLog" -> pure ReadLog
      "lastError" -> pure LastError
      "watch" -> pure Watch
      other -> fail ("no such call: " <> T.unpack other)

answer :: T.Text -> [(Aeson.Key, Value)] -> Value
answer name fields = object (("reply" .= name) : fields)

encodeReply :: Reply -> Lazy.ByteString
encodeReply =
  Aeson.encode . \case
    Done -> answer "done" []
    Digest digest -> answer "digest" ["digest" .= digest]
    Seen handshakes -> answer "handshakes" ["handshakes" .= handshakes]
    Made private public -> answer "keyPair" ["private" .= private, "public" .= public]
    Public public -> answer "publicKey" ["public" .= public]
    Shared shared -> answer "shared" ["shared" .= shared]
    KemMade handle public -> answer "kemKeyPair" ["handle" .= handle, "public" .= public]
    Sealed ciphertext secret -> answer "sealed" ["ciphertext" .= ciphertext, "secret" .= secret]
    Secret secret -> answer "secret" ["secret" .= secret]
    Lock found -> answer "lock" ["lock" .= fmap (object . pairFields "ed25519" "mlDsa") found]
    Signed signature -> answer "signature" (pairFields "ed25519" "mlDsa" signature)
    Valid valid -> answer "valid" ["valid" .= valid]
    Kept value -> answer "kept" ["value" .= value]
    Started started -> answer "applied" ["started" .= started]
    Choice on -> answer "wanted" ["on" .= on]
    Shown shown -> answer "state" ["state" .= shown]
    Logged text -> answer "log" ["text" .= text]
    Missed failure -> answer "lastError" ["error" .= failure]
    Watching -> answer "watching" []
    Failed problem text -> answer "error" ["code" .= problemCode problem, "message" .= text]

decodeReply :: Lazy.ByteString -> Either T.Text Reply
decodeReply body = mapLeft T.pack (Aeson.eitherDecode body >>= parseEither parser)
 where
  parser = withObject "reply" \fields ->
    fields .: "reply" >>= \case
      "done" -> pure Done
      "digest" -> Digest <$> fields .:? "digest"
      "handshakes" -> Seen <$> fields .: "handshakes"
      "keyPair" -> Made <$> fields .: "private" <*> fields .: "public"
      "publicKey" -> Public <$> fields .: "public"
      "shared" -> Shared <$> fields .: "shared"
      "kemKeyPair" -> KemMade <$> fields .: "handle" <*> fields .: "public"
      "sealed" -> Sealed <$> fields .: "ciphertext" <*> fields .: "secret"
      "secret" -> Secret <$> fields .: "secret"
      "lock" -> fields .:? "lock" >>= fmap Lock . traverse (withObject "lock" \found -> pairFrom found "ed25519" "mlDsa")
      "signature" -> Signed <$> pairFrom fields "ed25519" "mlDsa"
      "valid" -> Valid <$> fields .: "valid"
      "kept" -> Kept <$> fields .:? "value"
      "applied" -> Started <$> fields .: "started"
      "wanted" -> Choice <$> fields .: "on"
      "state" -> Shown <$> fields .: "state"
      "log" -> Logged <$> fields .: "text"
      "lastError" -> Missed <$> fields .:? "error"
      "watching" -> pure Watching
      "error" -> Failed <$> (fields .: "code" >>= problemFrom) <*> fields .: "message"
      other -> fail ("no such reply: " <> T.unpack other)
  problemFrom code = maybe (fail ("no such code: " <> T.unpack code)) pure (lookup code [(problemCode problem, problem) | problem <- enumerate])

-- | What the helper pushes to the app on a watching connection, as the other platforms push it on island/events.
data Pushed
  = StateChanged T.Text
  | LinkChanged T.Text Integer
  | Woke
  | LogWritten T.Text
  deriving stock (Eq, Show)

event :: T.Text -> [(Aeson.Key, Value)] -> Value
event name fields = object (("event" .= name) : fields)

encodePushed :: Pushed -> Lazy.ByteString
encodePushed =
  Aeson.encode . \case
    StateChanged state -> event "state" ["state" .= state]
    LinkChanged key handshake -> event "link" ["key" .= key, "handshake" .= handshake]
    Woke -> event "wake" []
    LogWritten text -> event "log" ["line" .= text]

decodePushed :: Lazy.ByteString -> Either T.Text Pushed
decodePushed body = mapLeft T.pack (Aeson.eitherDecode body >>= parseEither parser)
 where
  parser = withObject "event" \fields ->
    fields .: "event" >>= \case
      "state" -> StateChanged <$> fields .: "state"
      "link" -> LinkChanged <$> fields .: "key" <*> fields .: "handshake"
      "wake" -> pure Woke
      "log" -> LogWritten <$> fields .: "line"
      other -> fail ("no such event: " <> T.unpack other)
