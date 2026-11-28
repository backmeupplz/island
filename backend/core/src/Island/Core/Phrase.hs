module Island.Core.Phrase
  ( PhraseError (..)
  , phraseOf
  , entropyOf
  , recoverySeeds
  , wordlistDigest
  , wordlist
  ) where

import Control.Monad (unless, when)
import Crypto.Hash (Digest, SHA256, hash)
import Crypto.KDF.HKDF qualified as HKDF
import Data.Bits (shift, (.&.), (.|.))
import Data.ByteArray (convert)
import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Island.Core.Words (wordlist)

data PhraseError
  = WrongLength Int
  | UnknownWord T.Text
  | BadChecksum
  deriving stock (Eq, Show)

entropyBytes :: Int
entropyBytes = 32

phraseWords :: Int
phraseWords = 24

byIndex :: Map.Map Integer T.Text
byIndex = Map.fromList (zip [0 .. 2047] wordlist)

byWord :: Map.Map T.Text Integer
byWord = Map.fromList (zip wordlist [0 .. 2047])

checksumOf :: ByteString.ByteString -> Integer
checksumOf entropy = number (ByteString.take 1 (convert (hash entropy :: Digest SHA256)))

number :: ByteString.ByteString -> Integer
number = ByteString.foldl' (\total byte -> shift total 8 .|. toInteger byte) 0

bytesOf :: Int -> Integer -> ByteString.ByteString
bytesOf count value = ByteString.pack [fromInteger (shift value (negate (8 * (count - 1 - at))) .&. 255) | at <- [0 .. count - 1]]

phraseOf :: ByteString.ByteString -> Either PhraseError [T.Text]
phraseOf entropy
  | ByteString.length entropy /= entropyBytes = Left (WrongLength (ByteString.length entropy))
  | otherwise = Right [Map.findWithDefault "" (shift bits (negate (11 * (phraseWords - 1 - at))) .&. 2047) byIndex | at <- [0 .. phraseWords - 1]]
 where
  bits = shift (number entropy) 8 .|. checksumOf entropy

entropyOf :: T.Text -> Either PhraseError ByteString.ByteString
entropyOf typed = do
  let given = T.words (T.toLower typed)
  when (length given /= phraseWords) (Left (WrongLength (length given)))
  indices <- traverse (\word -> maybe (Left (UnknownWord word)) Right (Map.lookup word byWord)) given
  let bits = foldr (.|.) 0 (zipWith (\at index -> shift index (11 * (phraseWords - 1 - at))) [0 .. phraseWords - 1] indices)
      entropy = bytesOf entropyBytes (shift bits (-8))
  unless (checksumOf entropy == bits .&. 255) (Left BadChecksum)
  pure entropy

recoverySeeds :: ByteString.ByteString -> ByteString.ByteString
recoverySeeds entropy = HKDF.expand (HKDF.extract (TE.encodeUtf8 "island/v1 recovery") entropy :: HKDF.PRK SHA256) (TE.encodeUtf8 "lock keys") 64

wordlistDigest :: ByteString.ByteString
wordlistDigest = convert (hash (TE.encodeUtf8 (T.unlines wordlist)) :: Digest SHA256)
