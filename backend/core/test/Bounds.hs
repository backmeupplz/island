module Main (main) where

import Control.Monad (when)
import Data.ByteString qualified as ByteString
import Data.Either (fromRight)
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

prop_stream_sending_is_bounded :: Property
prop_stream_sending_is_bounded = property do
  budget <- forAll (Gen.int (Range.linear 0 8192))
  pool <- forAll (Gen.list (Range.linear 1 6) (Gen.bytes (Range.linear 0 512)))
  messages <- forAll (Gen.list (Range.linear 0 5000) (Gen.element pool))
  let run sent sentSoFar = \case
        [] -> (sent, reverse sentSoFar, False)
        bytes : rest -> case sending budget bytes sent of
          Unchanged -> run sent sentSoFar rest
          Spent -> (sent, reverse sentSoFar, True)
          Send next -> run next (bytes : sentSoFar) rest
      (final, delivered, stopped) = run nothingSent [] messages
      largest = foldr (max . ByteString.length) 0 pool
  assert (spent final <= budget + largest)
  spent final === sum (fmap ByteString.length delivered)
  assert (changing delivered)
  when stopped (assert (spent final >= budget))

changing :: [ByteString.ByteString] -> Bool
changing = \case
  first : rest@(second : _) -> first /= second && changing rest
  _ -> True

data Relaying = Offered Int Word64 | Withdrawn Word64
  deriving stock (Show)

prop_offers_stay_bounded :: Property
prop_offers_stay_bounded = property do
  senders <- forAll (Gen.int (Range.linear 1 6))
  events <- forAll (Gen.list (Range.linear 0 3000) (Gen.frequency [(3, Offered <$> Gen.int (Range.constant 0 (senders - 1)) <*> Gen.word64 (Range.constant 0 400)), (1, Withdrawn <$> Gen.word64 (Range.constant 0 400))]))
  let step table = \case
        Offered sender number -> fromRight table (place id number (T.pack (show sender)) table)
        Withdrawn number -> Map.delete number table
      tables = scanl step Map.empty events
  for_ tables \table -> do
    assert (Map.size table <= offerLimit * senders)
    for_ [0 .. senders - 1] \sender -> assert (Map.size (Map.filter (== T.pack (show sender)) table) <= offerLimit)
  let final = foldl' step Map.empty events
  Map.foldrWithKey (\number _ -> Map.delete number) final final === Map.empty

prop_offers_refuse_a_crowd :: Property
prop_offers_refuse_a_crowd = property do
  extra <- forAll (Gen.int (Range.linear 1 50))
  let table = foldl' (\held number -> fromRight held (place id number "member" held)) Map.empty [1 .. fromIntegral (offerLimit + extra)]
  Map.size table === offerLimit
  place id 0 "member" table === Left Crowded
  place id 1 "other" table === Left Taken
  fmap Map.size (place id 0 "other" table) === Right (offerLimit + 1)
