module Island.Server.Sampler
  ( Sampler (..)
  , Listener
  , newSampler
  , listen
  , heard
  , awaitPeer
  , keepSampling
  , untilKeyed
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (withAsync)
import Control.Concurrent.STM (STM, TChan, TVar, atomically, check, dupTChan, newBroadcastTChanIO, newTVarIO, orElse, readTChan, readTVar, registerDelay, writeTChan, writeTVar)
import Control.Monad (unless, when)
import Data.Either (isLeft)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Island.Core.Dump (PeerState)
import Island.Core.Sampler (Sampled, Transition, concerning, sample)
import Island.Server.Env (Clock (..), Journal (..))
import Island.Server.Netlink (linkGroups, watchChanges)
import Island.Server.Wg (Wg (..), describeWgError)

data Sampler = Sampler
  { latest :: TVar [PeerState]
  , sampled :: TVar Sampled
  , published :: TChan [Transition]
  }

newtype Listener = Listener (TChan [Transition])

newSampler :: IO Sampler
newSampler = Sampler <$> newTVarIO [] <*> newTVarIO Map.empty <*> newBroadcastTChanIO

listen :: Sampler -> IO Listener
listen sampler = Listener <$> atomically (dupTChan sampler.published)

heard :: Listener -> STM [Transition]
heard (Listener channel) = readTChan channel

awaitPeer :: Integer -> T.Text -> Listener -> IO Bool
awaitPeer seconds key listener = do
  backstop <- registerDelay (fromIntegral seconds * 1_000_000)
  let go =
        atomically ((Just <$> heard listener) `orElse` (Nothing <$ (readTVar backstop >>= check))) >>= \case
          Nothing -> pure False
          Just transitions
            | any (concerning key) transitions -> pure True
            | otherwise -> go
  go

keepSampling :: Clock -> Journal -> Wg -> T.Text -> Sampler -> IO ()
keepSampling clock journal wg interface sampler = go False
 where
  go failing = do
    outcome <- wg.peers interface
    now <- clock.now
    case outcome of
      Left failure -> unless failing (journal.write ("WireGuard could not be read: " <> describeWgError failure))
      Right peers -> atomically do
        before <- readTVar sampler.sampled
        let (after, transitions) = sample now peers before
        writeTVar sampler.sampled after
        writeTVar sampler.latest peers
        unless (null transitions) (writeTChan sampler.published transitions)
    -- The one clock that reads WireGuard: neither the kernel nor wireguard-go announces a handshake.
    threadDelay 1_000_000
    go (isLeft outcome)

untilKeyed :: Journal -> Wg -> T.Text -> IO T.Text
untilKeyed journal wg interface = do
  changed <- newTVarIO False
  let watched = watchChanges linkGroups (atomically (writeTVar changed True)) >>= either (journal.write . ("link changes could not be watched: " <>) . T.pack . show) pure
      go =
        wg.ownKey interface >>= \case
          Right key | not (T.null key) -> pure key
          outcome -> do
            journal.write (either describeWgError (const ("the WireGuard key of " <> interface <> " is not readable yet")) outcome)
            -- One logged backstop: setting a WireGuard key announces nothing, so look again after 30 s if no link change came.
            backstop <- registerDelay 30_000_000
            late <- atomically ((False <$ (readTVar changed >>= check >> writeTVar changed False)) `orElse` (True <$ (readTVar backstop >>= check)))
            when late (journal.write "no link change came; looking for the WireGuard key again")
            go
  withAsync watched (const go)
