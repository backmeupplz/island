module Island.Server.Tunneld.Daemon
  ( Settings (..)
  , Applied (..)
  , Daemon (..)
  , Pushing (..)
  , newPushing
  , note
  , push
  , nudge
  , lookEvery
  ) where

import Control.Concurrent.MVar (MVar)
import Control.Concurrent.STM (TChan, TVar, atomically, newBroadcastTChanIO, newTVarIO, writeTChan, writeTVar)
import Data.IORef (IORef, newIORef)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Word (Word32)
import Island.Core.EdgeFilter (EdgeRule)
import Island.Core.Quick (Quick)
import Island.Server.Env (Journal)
import Island.Server.Tunneld.Crypto (Kems)
import Island.Server.Tunneld.Device (Device)
import Island.Server.Tunneld.Logbook (Entry (..), Logbook, recorded)
import Island.Server.Tunneld.Message (Pushed (..))

data Settings = Settings
  { socket :: FilePath
  , interface :: T.Text
  , state :: FilePath
  , pkcheck :: Maybe FilePath
  , group :: T.Text
  , forgetAfter :: Int
  }

data Applied = Applied
  { text :: T.Text
  , quick :: Quick
  , edge :: Maybe EdgeRule
  , trimmed :: Bool
  , owner :: Word32
  }

data Pushing = Pushing
  { pushed :: TChan (Maybe Word32, Pushed)
  , watchers :: TVar Int
  , shown :: IORef (Maybe T.Text)
  , handshook :: IORef (Map.Map T.Text Integer)
  , nudged :: TVar Bool
  }

newPushing :: IO Pushing
newPushing = Pushing <$> newBroadcastTChanIO <*> newTVarIO 0 <*> newIORef Nothing <*> newIORef Map.empty <*> newTVarIO False

data Daemon = Daemon
  { settings :: Settings
  , journal :: Journal
  , applied :: MVar (Maybe Applied)
  , heard :: IORef Double
  , kems :: Kems
  , device :: Device
  , logbook :: Logbook
  , resolver :: Maybe FilePath
  , dns :: IORef (Maybe (Word32, [T.Text]))
  , links :: IORef (Map.Map T.Text Bool)
  , aged :: IORef Double
  , retry :: IORef (Double, Double)
  , failure :: IORef (Maybe T.Text)
  , pushing :: Pushing
  }

{- | How often the helper reads WireGuard: the tunnel's one sampler, as neither the kernel nor wireguard-go announces a
handshake. Everything else it does is driven by the app's calls, netlink and logind.
-}
lookEvery :: Int
lookEvery = 5

note :: Daemon -> Word32 -> T.Text -> Bool -> T.Text -> IO ()
note daemon uid category failed message = recorded daemon.logbook Entry{uid, origin = "tunnel", category, failed, message} >>= push daemon (Just uid) . LogWritten

push :: Daemon -> Maybe Word32 -> Pushed -> IO ()
push daemon to event = atomically (writeTChan daemon.pushing.pushed (to, event))

nudge :: Daemon -> IO ()
nudge daemon = atomically (writeTVar daemon.pushing.nudged True)
