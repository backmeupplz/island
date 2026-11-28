module Island.Server.Tunneld.Daemon
  ( Settings (..)
  , Applied (..)
  , Daemon (..)
  , note
  , lookEvery
  ) where

import Control.Concurrent.MVar (MVar)
import Data.IORef (IORef)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Word (Word32)
import Island.Core.EdgeFilter (EdgeRule)
import Island.Core.Quick (Quick)
import Island.Server.Env (Journal)
import Island.Server.Tunneld.Crypto (Kems)
import Island.Server.Tunneld.Device (Device)
import Island.Server.Tunneld.Logbook (Entry (..), Logbook, record)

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
  }

lookEvery :: Int
lookEvery = 5

note :: Daemon -> Word32 -> T.Text -> Bool -> T.Text -> IO ()
note daemon uid category failed message = record daemon.logbook Entry{uid, origin = "tunnel", category, failed, message}
