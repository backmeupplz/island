module Island.Server.Env
  ( Clock (..)
  , Journal (..)
  , HasClock (..)
  , HasJournal (..)
  , systemClock
  , stderrJournal
  , trySync
  ) where

import Control.Exception (SomeAsyncException, SomeException, fromException, throwIO, try)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Time.Clock.POSIX (getPOSIXTime)
import System.IO (stderr)

newtype Clock = Clock {now :: IO Integer}

newtype Journal = Journal {write :: T.Text -> IO ()}

class HasClock env where
  clock :: env -> Clock

class HasJournal env where
  journal :: env -> Journal

systemClock :: Clock
systemClock = Clock{now = floor <$> getPOSIXTime}

stderrJournal :: Journal
stderrJournal = Journal{write = TIO.hPutStrLn stderr}

trySync :: IO a -> IO (Either SomeException a)
trySync action =
  try action >>= \case
    Left failure | Just (_ :: SomeAsyncException) <- fromException failure -> throwIO failure
    outcome -> pure outcome
