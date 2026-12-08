module Island.Core.Streams
  ( Streams
  , Sent
  , noStreams
  , entered
  , departed
  , isCurrent
  , watched
  , nothingSent
  , sending
  , reopenAfter
  , reopensAtOnce
  ) where

import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.Text qualified as T

data Streams = Streams
  { counter :: !Int
  , latest :: !(Map.Map T.Text Int)
  }
  deriving stock (Eq, Show)

newtype Sent = Sent (Maybe ByteString.ByteString)
  deriving stock (Eq, Show)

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
nothingSent = Sent Nothing

sending :: Bool -> ByteString.ByteString -> Sent -> Maybe Sent
sending due bytes (Sent previous)
  | not due && previous == Just bytes = Nothing
  | otherwise = Just (Sent (Just bytes))

reopenAfter :: Integer
reopenAfter = 30

reopensAtOnce :: Bool -> Integer -> Bool
reopensAtOnce handled lasted = handled && lasted >= reopenAfter
