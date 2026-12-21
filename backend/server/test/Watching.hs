{-# LANGUAGE TemplateHaskell #-}

module Watching
  ( watchingTests
  ) where

import Control.Concurrent (forkIO, killThread, newEmptyMVar, putMVar, takeMVar)
import Control.Concurrent.STM (TVar, atomically, modifyTVar', newTVarIO, readTVar, readTVarIO, writeTVar)
import Control.Concurrent.STM qualified as STM
import Control.Exception (bracket)
import Control.Monad (void)
import Data.ByteString qualified as ByteString
import Data.Traversable (for)
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Map.Strict qualified as Map
import Hedgehog
import Island.Core.Dump (Endpoint (..))
import Island.Core.Sampler (Seen (..))
import Island.Server.DrainFiles (drainPublic)
import Island.Server.Env (Clock (..))
import Island.Server.Hub (publishInputs, readDrain)
import Island.Server.Sightings (live)
import Island.Server.Watch (Stream (..), Watched (..), stillReporting, streaming)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Timeout (timeout)

watchingTests :: Group
watchingTests = $$discover

fresh :: IO Watched
fresh = Watched <$> newTVarIO [] <*> newTVarIO Nothing <*> newTVarIO Map.empty <*> newTVarIO Map.empty <*> newTVarIO Nothing <*> newTVarIO Nothing

never :: IO (TVar Bool)
never = newTVarIO False

reached :: TVar Int -> Int -> IO Bool
reached pushed count = (/= Nothing) <$> timeout 5_000_000 (atomically (readTVar pushed >>= STM.check . (>= count)))

prop_news_faster_than_liveness_keeps_the_callers_candidates_past_five_minutes :: Property
prop_news_faster_than_liveness_keeps_the_callers_candidates_past_five_minutes = withTests 1 $ property do
  let started = 1_800_000_000
      partner = "partner"
      caller = "caller"
  (kept, every) <- evalIO do
    clock <- newIORef started
    watched <- fresh
    atomically (writeTVar watched.candidates (Map.singleton caller ([Endpoint "192.168.1.5" 51820], "start", started)))
    pushed <- newTVarIO 0
    let stream =
          Stream
            { look = readTVarIO watched.links
            , isNews = \sent view -> pure (sent /= view)
            , report = stillReporting Clock{now = readIORef clock} watched.candidates caller
            , push = \_ -> atomically (modifyTVar' pushed (+ 1))
            , quiet = never
            }
    bracket (forkIO (streaming watched stream)) killThread \_ -> do
      first <- reached pushed 1
      steps <- for [1 .. 40 :: Int] \step -> do
        modifyIORef' clock (+ 10)
        atomically (writeTVar watched.links (Map.singleton partner Seen{endpoint = Just (Endpoint "198.51.100.7" 51820), handshake = started, since = 0, alive = odd step, silent = False}))
        reached pushed (step + 1)
      now <- readIORef clock
      held <- readTVarIO watched.candidates
      pure (Map.member caller (live now held), first && and steps)
  every === True
  kept === True

prop_a_drain_made_then_rotated_under_an_open_stream_is_pushed_and_wakes_the_publisher :: Property
prop_a_drain_made_then_rotated_under_an_open_stream_is_pushed_and_wakes_the_publisher = withTests 1 $ property do
  (seen, woke) <- evalIO $ withSystemTempDirectory "island-drain" \directory -> do
    watched <- fresh
    pushed <- newTVarIO 0
    views <- newIORef []
    let keys = drainPublic directory
        resample = readDrain keys watched.drainKeys
        inputs = publishInputs watched.members watched.current watched.publicEndpoint watched.drainKeys
        write agreement kem = do
          ByteString.writeFile (directory </> "x25519.pub") agreement
          ByteString.writeFile (directory </> "kem.pub") kem
        stream =
          Stream
            { look = readTVarIO watched.drainKeys
            , isNews = \sent view -> pure (sent /= view)
            , report = pure ()
            , push = \view -> modifyIORef' views (<> [view]) >> atomically (modifyTVar' pushed (+ 1))
            , quiet = never
            }
    resample
    bracket (forkIO (streaming watched stream)) killThread \_ -> do
      void (reached pushed 1)
      before <- atomically inputs
      publisher <- newEmptyMVar
      _ <- forkIO (atomically (inputs >>= STM.check . (/= before)) >> putMVar publisher ())
      write (ByteString.replicate 32 1) (ByteString.replicate 1184 2)
      resample
      void (reached pushed 2)
      woke <- timeout 5_000_000 (takeMVar publisher)
      write (ByteString.replicate 32 3) (ByteString.replicate 1184 4)
      resample
      void (reached pushed 3)
      (,woke) <$> readIORef views
  seen
    === [ Nothing
        , Just (ByteString.replicate 32 1, ByteString.replicate 1184 2)
        , Just (ByteString.replicate 32 3, ByteString.replicate 1184 4)
        ]
  woke === Just ()
