{-# LANGUAGE TemplateHaskell #-}

module Main (main) where

import Data.ByteString qualified as ByteString
import Data.Foldable (for_)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Word (Word64)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Offers
import Island.Core.Streams

main :: IO ()
main = defaultMain [checkParallel $$discover]

data Watching = Open Int | Close Int Bool
  deriving stock (Show)

prop_streams_keep_one_per_key :: Property
prop_streams_keep_one_per_key = property do
  keyCount <- forAll (Gen.int (Range.linear 1 6))
  events <- forAll (Gen.list (Range.linear 0 3000) (Gen.choice [Open <$> Gen.int (Range.constant 0 (keyCount - 1)), Close <$> Gen.int (Range.constant 0 (keyCount - 1)) <*> Gen.bool]))
  let keyOf index = T.pack ("member " <> show index)
      step (streams, held) = \case
        Open index -> let (ticket, next) = entered (keyOf index) streams in (next, (keyOf index, ticket) : held)
        Close index newest -> case (if newest then id else reverse) (filter ((== keyOf index) . fst) held) of
          (key, ticket) : _ -> (departed key ticket streams, filter (/= (key, ticket)) held)
          [] -> (streams, held)
      states = scanl step (noStreams, []) events
  for_ states \(streams, held) -> do
    assert (watched streams <= keyCount)
    for_ [0 .. keyCount - 1] \index -> assert (length (filter (\(key, ticket) -> key == keyOf index && isCurrent key ticket streams) held) <= 1)
  let (final, left) = foldl' step (noStreams, []) events
  watched (foldr (uncurry departed) final left) === 0

prop_streams_newest_supersedes :: Property
prop_streams_newest_supersedes = property do
  opens <- forAll (Gen.int (Range.linear 2 500))
  let key = "member"
      (tickets, streams) = foldl' (\(held, current) _ -> let (ticket, next) = entered key current in (ticket : held, next)) ([], noStreams) [1 .. opens]
  case tickets of
    newest : older -> do
      assert (isCurrent key newest streams)
      assert (not (any (\ticket -> isCurrent key ticket streams) older))
      watched (foldr (departed key) streams older) === 1
      watched (departed key newest streams) === 0
    [] -> failure

prop_stream_sends_each_change_once :: Property
prop_stream_sends_each_change_once = property do
  pool <- forAll (Gen.list (Range.linear 1 6) (Gen.bytes (Range.linear 0 64)))
  messages <- forAll (Gen.list (Range.linear 0 5000) (Gen.element pool))
  let run sent delivered = \case
        [] -> reverse delivered
        bytes : rest -> case sending False bytes sent of
          Nothing -> run sent delivered rest
          Just next -> run next (bytes : delivered) rest
      delivered = run nothingSent [] messages
  assert (changing delivered)
  delivered === collapsed messages

prop_stream_sends_whenever_due :: Property
prop_stream_sends_whenever_due = property do
  pool <- forAll (Gen.list (Range.linear 1 6) (Gen.bytes (Range.linear 0 64)))
  messages <- forAll (Gen.list (Range.linear 0 2000) ((,) <$> Gen.bool <*> Gen.element pool))
  let run sent delivered = \case
        [] -> reverse delivered
        (due, bytes) : rest -> case sending due bytes sent of
          Nothing -> run sent delivered rest
          Just next -> run next ((due, bytes) : delivered) rest
      delivered = run nothingSent [] messages
  length (filter fst delivered) === length (filter fst messages)
  assert (steady delivered)

steady :: [(Bool, ByteString.ByteString)] -> Bool
steady = \case
  (_, before) : rest@((due, bytes) : _) -> (due || before /= bytes) && steady rest
  _ -> True

collapsed :: [ByteString.ByteString] -> [ByteString.ByteString]
collapsed = \case
  first : rest@(second : _) | first == second -> collapsed rest
  first : rest -> first : collapsed rest
  [] -> []

changing :: [ByteString.ByteString] -> Bool
changing = \case
  first : rest@(second : _) -> first /= second && changing rest
  _ -> True

data Relaying = Offered Int Word64 | Withdrawn Word64
  deriving stock (Show)

prop_offers_leave_no_trace :: Property
prop_offers_leave_no_trace = property do
  events <- forAll (Gen.list (Range.linear 0 3000) (Gen.frequency [(3, Offered <$> Gen.int (Range.constant 0 5) <*> Gen.word64 (Range.constant 0 400)), (1, Withdrawn <$> Gen.word64 (Range.constant 0 400))]))
  let step (table, placed) = \case
        Offered sender number -> maybe (table, placed) (,number : placed) (place number sender table)
        Withdrawn number -> (Map.delete number table, placed)
      (final, placed) = foldl' step (Map.empty, []) events
  assert (all (`elem` placed) (Map.keys final))
  foldr Map.delete final placed === Map.empty

prop_offers_keep_their_number :: Property
prop_offers_keep_their_number = property do
  number <- forAll (Gen.word64 Range.linearBounded)
  let table = Map.singleton number (0 :: Int)
  place number 1 table === Nothing
  fmap Map.size (place (number + 1) 1 table) === Just 2
