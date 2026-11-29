module Island.Core.Address
  ( Address (..)
  , Pool (..)
  , AllocationError (..)
  , FixedError (..)
  , parseAddress
  , renderAddress
  , allocate
  , allocateOrdinary
  , fixedAt
  ) where

import Data.Bits (shift, (.&.), (.|.))
import Data.List (find)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Read qualified as Read
import Data.Word (Word32)

newtype Address = Address Word32
  deriving stock (Eq, Ord, Show)

data Pool = Pool
  { first :: Address
  , last :: Address
  }
  deriving stock (Eq, Show)

data AllocationError = PoolExhausted
  deriving stock (Eq, Show)

data FixedError
  = OutsidePool
  | AddressTaken
  deriving stock (Eq, Show, Enum, Bounded)

parseAddress :: T.Text -> Maybe Address
parseAddress text = case traverse octet (T.splitOn "." text) of
  Just [a, b, c, d] -> Just (Address (shift a 24 .|. shift b 16 .|. shift c 8 .|. d))
  _ -> Nothing
 where
  octet :: T.Text -> Maybe Word32
  octet part = case Read.decimal part of
    Right (value, rest) | T.null rest, value <= (255 :: Integer) -> Just (fromInteger value)
    _ -> Nothing

renderAddress :: Address -> T.Text
renderAddress (Address word) =
  T.intercalate "." [T.pack (show (shift word (negate offset) .&. 255)) | offset <- [24, 16, 8, 0]]

allocate :: Pool -> Set.Set Address -> Either AllocationError Address
allocate pool taken =
  maybe (Left PoolExhausted) Right (find (`Set.notMember` taken) (candidates pool))

candidates :: Pool -> [Address]
candidates pool = case (pool.first, pool.last) of
  (Address from, Address to) -> Address <$> [from .. to]

allocateOrdinary :: Pool -> Set.Set Address -> Set.Set Address -> Either AllocationError Address
allocateOrdinary pool limited taken = allocate pool (Set.union taken limited)

fixedAt :: Pool -> Set.Set Address -> Address -> Either FixedError Address
fixedAt pool taken address
  | address < pool.first || address > pool.last = Left OutsidePool
  | Set.member address taken = Left AddressTaken
  | otherwise = Right address
