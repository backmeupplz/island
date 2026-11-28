module Island.Server.Lock
  ( LockPrivate (..)
  , LockPublic (..)
  , Signature (..)
  , lockKeyPair
  , lockFromSeeds
  , sign
  , verify
  , publicLength
  , signatureLength
  ) where

import Data.ByteString qualified as ByteString
import Data.ByteString.Internal qualified as Internal
import Data.ByteString.Unsafe (unsafeUseAsCString, unsafeUseAsCStringLen)
import Foreign.C.Types (CInt (..), CSize (..), CUChar)
import Foreign.Ptr (Ptr, castPtr)

foreign import ccall unsafe "island_lock_keypair" c_keypair :: Ptr CUChar -> Ptr CUChar -> Ptr CUChar -> Ptr CUChar -> IO CInt
foreign import ccall unsafe "island_lock_from_seeds" c_fromSeeds :: Ptr CUChar -> Ptr CUChar -> Ptr CUChar -> Ptr CUChar -> Ptr CUChar -> IO CInt
foreign import ccall unsafe "island_lock_sign" c_sign :: Ptr CUChar -> Ptr CUChar -> Ptr CUChar -> CSize -> Ptr CUChar -> Ptr CUChar -> IO CInt
foreign import ccall unsafe "island_lock_verify" c_verify :: Ptr CUChar -> Ptr CUChar -> Ptr CUChar -> CSize -> Ptr CUChar -> Ptr CUChar -> IO CInt

data LockPublic = LockPublic
  { ed25519 :: ByteString.ByteString
  , mlDsa :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data LockPrivate = LockPrivate
  { ed25519 :: ByteString.ByteString
  , mlDsa :: ByteString.ByteString
  }

data Signature = Signature
  { ed25519 :: ByteString.ByteString
  , mlDsa :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

publicLength :: (Int, Int)
publicLength = (32, 1952)

privateLength :: (Int, Int)
privateLength = (32, 4032)

signatureLength :: (Int, Int)
signatureLength = (64, 3309)

lockKeyPair :: IO (Maybe (LockPublic, LockPrivate))
lockKeyPair = do
  (edPublic, (edPrivate, (dsaPublic, (dsaPrivate, ok)))) <-
    Internal.createUptoN' (fst publicLength) \edPublicPtr ->
      fmap (fst publicLength,) . Internal.createUptoN' (fst privateLength) $ \edPrivatePtr ->
        fmap (fst privateLength,) . Internal.createUptoN' (snd publicLength) $ \dsaPublicPtr ->
          fmap (snd publicLength,) . Internal.createUptoN' (snd privateLength) $ \dsaPrivatePtr -> do
            ok <- c_keypair (castPtr edPublicPtr) (castPtr edPrivatePtr) (castPtr dsaPublicPtr) (castPtr dsaPrivatePtr)
            pure (snd privateLength, ok)
  pure if ok == 1 then Just (LockPublic{ed25519 = edPublic, mlDsa = dsaPublic}, LockPrivate{ed25519 = edPrivate, mlDsa = dsaPrivate}) else Nothing

lockFromSeeds :: ByteString.ByteString -> IO (Maybe (LockPublic, LockPrivate))
lockFromSeeds seeds
  | ByteString.length seeds /= 64 = pure Nothing
  | otherwise = unsafeUseAsCString seeds \seedsPtr -> do
      (edPublic, (edPrivate, (dsaPublic, (dsaPrivate, ok)))) <-
        Internal.createUptoN' (fst publicLength) \edPublicPtr ->
          fmap (fst publicLength,) . Internal.createUptoN' (fst privateLength) $ \edPrivatePtr ->
            fmap (fst privateLength,) . Internal.createUptoN' (snd publicLength) $ \dsaPublicPtr ->
              fmap (snd publicLength,) . Internal.createUptoN' (snd privateLength) $ \dsaPrivatePtr -> do
                ok <- c_fromSeeds (castPtr seedsPtr) (castPtr edPublicPtr) (castPtr edPrivatePtr) (castPtr dsaPublicPtr) (castPtr dsaPrivatePtr)
                pure (snd privateLength, ok)
      pure if ok == 1 then Just (LockPublic{ed25519 = edPublic, mlDsa = dsaPublic}, LockPrivate{ed25519 = edPrivate, mlDsa = dsaPrivate}) else Nothing

sign :: LockPrivate -> ByteString.ByteString -> IO (Maybe Signature)
sign private message
  | ByteString.length private.ed25519 /= fst privateLength || ByteString.length private.mlDsa /= snd privateLength = pure Nothing
  | otherwise =
      unsafeUseAsCString private.ed25519 \edPtr -> unsafeUseAsCString private.mlDsa \dsaPtr -> unsafeUseAsCStringLen message \(messagePtr, messageLength) -> do
        (edSignature, (dsaSignature, ok)) <-
          Internal.createUptoN' (fst signatureLength) \edSignaturePtr ->
            fmap (fst signatureLength,) . Internal.createUptoN' (snd signatureLength) $ \dsaSignaturePtr -> do
              ok <- c_sign (castPtr edPtr) (castPtr dsaPtr) (castPtr messagePtr) (fromIntegral messageLength) (castPtr edSignaturePtr) (castPtr dsaSignaturePtr)
              pure (snd signatureLength, ok)
        pure if ok == 1 then Just Signature{ed25519 = edSignature, mlDsa = dsaSignature} else Nothing

verify :: LockPublic -> ByteString.ByteString -> Signature -> IO Bool
verify public message signature
  | ByteString.length public.ed25519 /= fst publicLength
      || ByteString.length public.mlDsa /= snd publicLength
      || ByteString.length signature.ed25519 /= fst signatureLength
      || ByteString.length signature.mlDsa /= snd signatureLength =
      pure False
  | otherwise =
      unsafeUseAsCString public.ed25519 \edPtr -> unsafeUseAsCString public.mlDsa \dsaPtr -> unsafeUseAsCStringLen message \(messagePtr, messageLength) ->
        unsafeUseAsCString signature.ed25519 \edSignaturePtr -> unsafeUseAsCString signature.mlDsa \dsaSignaturePtr ->
          (== 1) <$> c_verify (castPtr edPtr) (castPtr dsaPtr) (castPtr messagePtr) (fromIntegral messageLength) (castPtr edSignaturePtr) (castPtr dsaSignaturePtr)
