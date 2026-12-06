module Island.Core.Offers
  ( place
  ) where

import Data.Map.Strict qualified as Map
import Data.Word (Word64)

place :: Word64 -> a -> Map.Map Word64 a -> Maybe (Map.Map Word64 a)
place number offer table
  | Map.member number table = Nothing
  | otherwise = Just (Map.insert number offer table)
