module Island.Core.Ssh
  ( Kind (..)
  , Holder (..)
  , Fleet (..)
  , Issued (..)
  , Certificate (..)
  , SshError (..)
  , ed25519Blob
  , parsePublicKey
  , renderPublicKey
  , parseCertificate
  , holders
  , identify
  , principalsOf
  , hostsOf
  , keyIdOf
  , lifetime
  , validity
  , validityArgument
  , renewDue
  , certifies
  , revoked
  , current
  , safeName
  ) where

import Control.Monad (unless, when)
import Control.Monad.Trans.Class (lift)
import Control.Monad.Trans.State.Strict (StateT, get, put, runStateT)
import Data.Aeson (FromJSON, ToJSON)
import Data.Bits (shift, (.&.), (.|.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Char (isAsciiLower, isDigit)
import Data.Foldable (find)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)
import GHC.Generics (Generic, Generically (..))
import Island.Core.Mesh (label)
import Numeric (showHex)

data Kind = User | Host
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving (FromJSON, ToJSON) via Generically Kind

data Holder = Holder
  { key :: T.Text
  , name :: T.Text
  , address :: T.Text
  , machine :: Bool
  }
  deriving stock (Eq, Show)

data Fleet = Fleet
  { domain :: T.Text
  , machines :: [Holder]
  , members :: [Holder]
  }
  deriving stock (Eq, Show)

data Issued = Issued
  { serial :: Word64
  , holder :: T.Text
  , kind :: Kind
  , principals :: [T.Text]
  , validBefore :: Word64
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Issued

data Certificate = Certificate
  { key :: ByteString.ByteString
  , serial :: Word64
  , kind :: Kind
  , keyId :: T.Text
  , principals :: [T.Text]
  , validAfter :: Word64
  , validBefore :: Word64
  , signer :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data SshError
  = NotEd25519
  | Malformed
  | Trailing
  | UnknownKind
  deriving stock (Eq, Show, Enum, Bounded)

ed25519 :: ByteString.ByteString
ed25519 = "ssh-ed25519"

ed25519Certificate :: ByteString.ByteString
ed25519Certificate = "ssh-ed25519-cert-v01@openssh.com"

ed25519Blob :: ByteString.ByteString -> ByteString.ByteString
ed25519Blob raw = string ed25519 <> string raw

string :: ByteString.ByteString -> ByteString.ByteString
string bytes = word32 (ByteString.length bytes) <> bytes

word32 :: Int -> ByteString.ByteString
word32 n = ByteString.pack [fromIntegral (shift n (negate offset) .&. 255) | offset <- [24, 16, 8, 0]]

renderPublicKey :: ByteString.ByteString -> T.Text
renderPublicKey raw = TE.decodeLatin1 ed25519 <> " " <> TE.decodeLatin1 (Base64.encode (ed25519Blob raw))

parsePublicKey :: T.Text -> Either SshError ByteString.ByteString
parsePublicKey text = do
  blob <- encoded ed25519 text
  readAll blob do
    algorithm <- field
    unless (algorithm == ed25519) (lift (Left NotEd25519))
    raw <- field
    unless (ByteString.length raw == 32) (lift (Left Malformed))
    pure raw

parseCertificate :: T.Text -> Either SshError Certificate
parseCertificate text = do
  blob <- encoded ed25519Certificate text
  readAll blob do
    algorithm <- field
    unless (algorithm == ed25519Certificate) (lift (Left NotEd25519))
    _ <- field
    key <- field
    unless (ByteString.length key == 32) (lift (Left Malformed))
    serial <- number 8
    kind <-
      number 4 >>= \case
        1 -> pure User
        2 -> pure Host
        _ -> lift (Left UnknownKind)
    keyId <- TE.decodeLatin1 <$> field
    principals <- field >>= lift . fmap (fmap TE.decodeLatin1) . strings
    validAfter <- number 8
    validBefore <- number 8
    _ <- field
    _ <- field
    _ <- field
    signer <- field
    _ <- field
    pure Certificate{key, serial, kind, keyId, principals, validAfter, validBefore, signer}

encoded :: ByteString.ByteString -> T.Text -> Either SshError ByteString.ByteString
encoded algorithm text = case T.words text of
  named : body : _ | TE.encodeUtf8 named == algorithm -> either (const (Left Malformed)) Right (Base64.decode (TE.encodeUtf8 body))
  _ -> Left NotEd25519

type Reading = StateT ByteString.ByteString (Either SshError)

readAll :: ByteString.ByteString -> Reading a -> Either SshError a
readAll bytes reading =
  runStateT reading bytes >>= \(value, rest) -> if ByteString.null rest then Right value else Left Trailing

number :: Int -> Reading Word64
number width = do
  bytes <- get
  when (ByteString.length bytes < width) (lift (Left Malformed))
  put (ByteString.drop width bytes)
  pure (foldl' (\acc byte -> shift acc 8 .|. fromIntegral byte) 0 (ByteString.unpack (ByteString.take width bytes)))

field :: Reading ByteString.ByteString
field = do
  size <- number 4
  bytes <- get
  when (fromIntegral (ByteString.length bytes) < size) (lift (Left Malformed))
  put (ByteString.drop (fromIntegral size) bytes)
  pure (ByteString.take (fromIntegral size) bytes)

strings :: ByteString.ByteString -> Either SshError [ByteString.ByteString]
strings bytes
  | ByteString.null bytes = Right []
  | otherwise = runStateT field bytes >>= \(one, rest) -> (one :) <$> strings rest

safeName :: T.Text -> Bool
safeName name = not (T.null name) && T.all (\character -> isAsciiLower character || isDigit character || character == '-') name

holders :: Fleet -> [Holder]
holders fleet = machines <> filter (\member -> member.name `notElem` fmap (.name) machines) labelled
 where
  machines = filter (\machine -> safeName machine.name) fleet.machines
  labelled = [Holder{key = member.key, name, address = member.address, machine = False} | member <- fleet.members, Just name <- [label member.name]]

identify :: Fleet -> T.Text -> Maybe Holder
identify fleet address = find (\holder -> holder.address == address) (holders fleet)

principalsOf :: T.Text -> Kind -> Holder -> Maybe [T.Text]
principalsOf domain kind holder = case kind of
  User -> Just [holder.name]
  Host
    | holder.machine -> Just [holder.name, holder.name <> "." <> domain, holder.address]
    | otherwise -> Nothing

hostsOf :: Fleet -> [T.Text]
hostsOf fleet = concat [principals | holder <- holders fleet, Just principals <- [principalsOf fleet.domain Host holder]]

keyIdOf :: Holder -> Word64 -> T.Text
keyIdOf holder serial = holder.name <> "/" <> T.pack (show serial)

lifetime :: Kind -> Word64
lifetime = const (7 * 86400)

validity :: Word64 -> Kind -> (Word64, Word64)
validity now kind = (now - min now 300, now + lifetime kind)

validityArgument :: (Word64, Word64) -> T.Text
validityArgument (after, before) = T.pack ("0x" <> showHex after "" <> ":0x" <> showHex before "")

renewDue :: Word64 -> Certificate -> Bool
renewDue now certificate =
  certificate.validBefore <= certificate.validAfter
    || now >= certificate.validAfter + shift (certificate.validBefore - certificate.validAfter) (-1)

certifies :: ByteString.ByteString -> ByteString.ByteString -> Kind -> Certificate -> Bool
certifies authority raw kind certificate =
  certificate.key == raw && certificate.kind == kind && certificate.signer == ed25519Blob authority

current :: Fleet -> Issued -> Bool
current fleet issued = any (\holder -> holder.key == issued.holder && principalsOf fleet.domain issued.kind holder == Just issued.principals) (holders fleet)

revoked :: Word64 -> Fleet -> [Issued] -> [Word64]
revoked now fleet ledger = [issued.serial | issued <- ledger, issued.validBefore > now, not (current fleet issued)]
