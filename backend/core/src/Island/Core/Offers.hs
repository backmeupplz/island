module Island.Core.Offers
  ( Refusal (..)
  , offerLimit
  , place
  ) where

import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Word (Word64)

data Refusal
  = Taken
  | Crowded
  deriving stock (Eq, Show, Enum, Bounded)

offerLimit :: Int
offerLimit = 8

place :: (a -> T.Text) -> Word64 -> a -> Map.Map Word64 a -> Either Refusal (Map.Map Word64 a)
place sender number offer table
  | Map.member number table = Left Taken
  | Map.size (Map.filter ((== sender offer) . sender) table) >= offerLimit = Left Crowded
  | otherwise = Right (Map.insert number offer table)
