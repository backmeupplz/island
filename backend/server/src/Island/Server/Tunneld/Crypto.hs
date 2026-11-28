module Island.Server.Tunneld.Crypto
  ( Kems
  , newKems
  , madeKeyPair
  , publicOf
  , agreed
  , kemMade
  , kemSealed
  , kemOpened
  , seedsPublic
  , seedsSigned
  , verified
  , pairOf
  , signatureOf
  ) where

import Control.Arrow ((&&&))
import Control.Concurrent.STM (TVar, atomically, newTVarIO, readTVar, stateTVar, writeTVar)
import Crypto.Error (CryptoFailable (..))
import Crypto.PubKey.Curve25519 qualified as Curve25519
import Data.ByteArray qualified as ByteArray
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Either.Extra (eitherToMaybe)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32, Word64)
import GHC.Clock (getMonotonicTime)
import Island.Server.Kem (Decapsulation, Encapsulated (..), decapsulate, encapsulate, keyPair)
import Island.Server.Lock qualified as Lock
import Island.Server.Tunneld.Message (Bytes (..), Pair (..), Problem (..), Reply (..))

data Kems = Kems
  { held :: TVar (Map.Map (Word32, Word64) (Decapsulation, Double))
  , counter :: TVar Word64
  }

newKems :: IO Kems
newKems = Kems <$> newTVarIO Map.empty <*> newTVarIO 1

lifetime :: Double
lifetime = 120

encoded :: (ByteArray.ByteArrayAccess bytes) => bytes -> T.Text
encoded = TE.decodeUtf8 . Base64.encode . ByteArray.convert

decoded :: T.Text -> Maybe ByteString.ByteString
decoded = eitherToMaybe . Base64.decode . TE.encodeUtf8 . T.strip

secretOf :: T.Text -> Maybe Curve25519.SecretKey
secretOf text =
  decoded text >>= \bytes ->
    if ByteString.length bytes /= 32
      then Nothing
      else case Curve25519.secretKey bytes of
        CryptoPassed key -> Just key
        CryptoFailed _ -> Nothing

madeKeyPair :: IO Reply
madeKeyPair = do
  secret <- Curve25519.generateSecretKey
  pure (Made (encoded secret) (encoded (Curve25519.toPublic secret)))

publicOf :: T.Text -> Reply
publicOf private = maybe (Failed TunnelProblem "not a WireGuard key") (Public . encoded . Curve25519.toPublic) (secretOf private)

agreed :: T.Text -> T.Text -> Reply
agreed private peer = case (secretOf private, decoded peer >>= theirs) of
  (Just own, Just other)
    | shared <- ByteArray.convert (Curve25519.dh other own)
    , ByteString.any (/= 0) shared ->
        Shared (Bytes shared)
  _ -> Failed TunnelProblem "not a pair of WireGuard keys"
 where
  theirs bytes =
    if ByteString.length bytes /= 32
      then Nothing
      else case Curve25519.publicKey bytes of
        CryptoPassed key -> Just key
        CryptoFailed _ -> Nothing

kemMade :: Kems -> Word32 -> IO Reply
kemMade kems uid = do
  now <- getMonotonicTime
  keyPair >>= \case
    Left _ -> pure (Failed KemProblem "an ML-KEM-768 key could not be made")
    Right (public, private) -> do
      handle <- atomically do
        handle <- stateTVar kems.counter \current -> (current, current + 1)
        kept <- readTVar kems.held
        writeTVar kems.held (Map.insert (uid, handle) (private, now) (Map.filter (\(_, born) -> now - born < lifetime) kept))
        pure handle
      pure (KemMade handle (Bytes public))

kemSealed :: Bytes -> IO Reply
kemSealed (Bytes public) =
  encapsulate public >>= \case
    Right sealed -> pure (Sealed (Bytes sealed.ciphertext) (Bytes sealed.secret))
    Left _ -> pure (Failed KemProblem "not a 1184-byte ML-KEM-768 encapsulation key")

kemOpened :: Kems -> Word32 -> Word64 -> Bytes -> IO Reply
kemOpened kems uid handle (Bytes ciphertext) = do
  now <- getMonotonicTime
  found <- atomically (stateTVar kems.held (Map.lookup (uid, handle) &&& Map.delete (uid, handle)))
  case found of
    Just (private, born)
      | now - born < lifetime ->
          decapsulate private ciphertext >>= \case
            Right secret -> pure (Secret (Bytes secret))
            Left _ -> pure (Failed KemProblem "no such key, or a malformed ciphertext")
    _ -> pure (Failed KemProblem "no such key, or a malformed ciphertext")

pairOf :: Lock.LockPublic -> Pair
pairOf public = Pair{ed25519 = Bytes public.ed25519, mlDsa = Bytes public.mlDsa}

signatureOf :: Lock.Signature -> Pair
signatureOf signature = Pair{ed25519 = Bytes signature.ed25519, mlDsa = Bytes signature.mlDsa}

seedsPublic :: Bytes -> IO Reply
seedsPublic (Bytes seeds) = maybe (Failed LockProblem "the seeds do not make a lock key") (Lock . Just . pairOf . fst) <$> Lock.lockFromSeeds seeds

seedsSigned :: Bytes -> Bytes -> IO Reply
seedsSigned (Bytes seeds) (Bytes message) =
  Lock.lockFromSeeds seeds >>= \case
    Nothing -> pure (Failed LockProblem "the seeds do not make a lock key")
    Just (_, private) -> maybe (Failed LockProblem "the lock key could not sign") (Signed . signatureOf) <$> Lock.sign private message

verified :: Pair -> Bytes -> Pair -> IO Reply
verified public (Bytes message) signature =
  Valid
    <$> Lock.verify
      Lock.LockPublic{ed25519 = bytesOf public.ed25519, mlDsa = bytesOf public.mlDsa}
      message
      Lock.Signature{ed25519 = bytesOf signature.ed25519, mlDsa = bytesOf signature.mlDsa}
 where
  bytesOf (Bytes bytes) = bytes
