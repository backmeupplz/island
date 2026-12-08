module Island.Server.Keyed
  ( untilKeyed
  ) where

import Control.Concurrent.Async (withAsync)
import Control.Concurrent.STM (atomically, check, newTVarIO, orElse, readTVar, registerDelay, writeTVar)
import Control.Monad (when)
import Data.Text qualified as T
import Island.Server.Env (Journal (..))
import Island.Server.Netlink (linkGroups, watchChanges)
import Island.Server.Wg (Wg (..), describeWgError)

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
