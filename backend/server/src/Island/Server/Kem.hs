module Island.Server.Kem
  ( Decapsulation
  , Encapsulated (..)
  , KemError (..)
  , publicKeyLength
  , ciphertextLength
  , keyPair
  , encapsulate
  , decapsulate
  , decapsulationBytes
  , decapsulationFrom
  ) where

import Data.ByteString qualified as ByteString
import Data.ByteString.Internal qualified as Internal
import Data.ByteString.Unsafe (unsafeUseAsCString)
import Foreign.C.Types (CInt (..), CUChar)
import Foreign.Ptr (Ptr, castPtr)

foreign import ccall unsafe "island_mlkem_keypair" c_keypair :: Ptr CUChar -> Ptr CUChar -> IO CInt
foreign import ccall unsafe "island_mlkem_encapsulate" c_encapsulate :: Ptr CUChar -> Ptr CUChar -> Ptr CUChar -> IO CInt
foreign import ccall unsafe "island_mlkem_decapsulate" c_decapsulate :: Ptr CUChar -> Ptr CUChar -> Ptr CUChar -> IO CInt

newtype Decapsulation = Decapsulation ByteString.ByteString

decapsulationBytes :: Decapsulation -> ByteString.ByteString
decapsulationBytes (Decapsulation private) = private

decapsulationFrom :: ByteString.ByteString -> Maybe Decapsulation
decapsulationFrom private = if ByteString.length private == privateKeyLength then Just (Decapsulation private) else Nothing

data Encapsulated = Encapsulated
  { ciphertext :: ByteString.ByteString
  , secret :: ByteString.ByteString
  }

data KemError
  = WrongLength
  | KemFailed
  deriving stock (Eq, Show)

publicKeyLength :: Int
publicKeyLength = 1184

ciphertextLength :: Int
ciphertextLength = 1088

privateKeyLength :: Int
privateKeyLength = 2400

secretLength :: Int
secretLength = 32

keyPair :: IO (Either KemError (ByteString.ByteString, Decapsulation))
keyPair = do
  (public, (private, ok)) <- Internal.createUptoN' publicKeyLength \publicPtr -> do
    (private, ok) <- Internal.createUptoN' privateKeyLength \privatePtr -> do
      ok <- c_keypair (castPtr publicPtr) (castPtr privatePtr)
      pure (privateKeyLength, ok)
    pure (publicKeyLength, (private, ok))
  pure (if ok == 1 then Right (public, Decapsulation private) else Left KemFailed)

encapsulate :: ByteString.ByteString -> IO (Either KemError Encapsulated)
encapsulate public
  | ByteString.length public /= publicKeyLength = pure (Left WrongLength)
  | otherwise = unsafeUseAsCString public \publicPtr -> do
      (ciphertext, (secret, ok)) <- Internal.createUptoN' ciphertextLength \ciphertextPtr -> do
        (secret, ok) <- Internal.createUptoN' secretLength \secretPtr -> do
          ok <- c_encapsulate (castPtr publicPtr) (castPtr ciphertextPtr) (castPtr secretPtr)
          pure (secretLength, ok)
        pure (ciphertextLength, (secret, ok))
      pure (if ok == 1 then Right Encapsulated{ciphertext, secret} else Left KemFailed)

decapsulate :: Decapsulation -> ByteString.ByteString -> IO (Either KemError ByteString.ByteString)
decapsulate (Decapsulation private) ciphertext
  | ByteString.length ciphertext /= ciphertextLength = pure (Left WrongLength)
  | otherwise = unsafeUseAsCString private \privatePtr -> unsafeUseAsCString ciphertext \ciphertextPtr -> do
      (secret, ok) <- Internal.createUptoN' secretLength \secretPtr -> do
        ok <- c_decapsulate (castPtr privatePtr) (castPtr ciphertextPtr) (castPtr secretPtr)
        pure (secretLength, ok)
      pure (if ok == 1 then Right secret else Left KemFailed)
