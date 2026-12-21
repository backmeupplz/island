module Island.Server.Random
  ( Random (..)
  , systemRandom
  ) where

import Data.Bits (shift, (.|.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.ByteString.Base64 qualified as Base64
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)
import Island.Core.Keys (Nonce, nonceOf)
import System.Entropy (getEntropy)
import Text.Printf (printf)

data Random = Random
  { code :: IO T.Text
  , pin :: IO T.Text
  , rotation :: IO Word64
  , throwaway :: IO T.Text
  , nonce :: IO Nonce
  }

systemRandom :: Random
systemRandom =
  Random
    { code = TE.decodeUtf8 . Base16.encode <$> getEntropy 24
    , pin = draw
    , rotation = ByteString.foldl' (\total byte -> shift total 8 .|. fromIntegral byte) 0 <$> getEntropy 8
    , throwaway = TE.decodeUtf8 . Base64.encode <$> getEntropy 32
    , nonce = either (fail . show) pure . nonceOf =<< getEntropy 12
    }
 where
  draw = do
    bytes <- getEntropy 2
    let value = ByteString.foldl' (\total byte -> shift total 8 .|. fromIntegral byte) (0 :: Int) bytes
    if value >= 10000 then draw else pure (T.pack (printf "%04d" value))
