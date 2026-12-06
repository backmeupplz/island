module Island.Core.Streams
  ( Streams
  , Sent
  , Sending (..)
  , streamBudget
  , noStreams
  , entered
  , departed
  , isCurrent
  , watched
  , nothingSent
  , spent
  , sending
  ) where

import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.Text qualified as T

data Streams = Streams
  { counter :: !Int
  , latest :: !(Map.Map T.Text Int)
  }
  deriving stock (Eq, Show)

data Sent = Sent
  { total :: !Int
  , previous :: !(Maybe ByteString.ByteString)
  }
  deriving stock (Eq, Show)

data Sending
  = Unchanged
  | Spent
  | Send Sent
  deriving stock (Eq, Show)

streamBudget :: Int
streamBudget = 1_048_576

noStreams :: Streams
noStreams = Streams{counter = 0, latest = Map.empty}

entered :: T.Text -> Streams -> (Int, Streams)
entered key streams = (ticket, Streams{counter = ticket, latest = Map.insert key ticket streams.latest})
 where
  ticket = streams.counter + 1

departed :: T.Text -> Int -> Streams -> Streams
departed key ticket streams = streams{latest = Map.update (\held -> if held == ticket then Nothing else Just held) key streams.latest}

isCurrent :: T.Text -> Int -> Streams -> Bool
isCurrent key ticket streams = Map.lookup key streams.latest == Just ticket

watched :: Streams -> Int
watched streams = Map.size streams.latest

nothingSent :: Sent
nothingSent = Sent{total = 0, previous = Nothing}

spent :: Sent -> Int
spent sent = sent.total

sending :: Int -> ByteString.ByteString -> Sent -> Sending
sending budget bytes sent
  | sent.previous == Just bytes = Unchanged
  | sent.total >= budget = Spent
  | otherwise = Send Sent{total = sent.total + ByteString.length bytes, previous = Just bytes}
