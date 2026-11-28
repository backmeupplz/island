module Island.Server.Catchup
  ( heard
  , catchUp
  , pairDirectly
  ) where

import Control.Concurrent.STM (TVar, atomically, readTVarIO, writeTVar)
import Control.Monad (when)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Island.Core.Roster (Roster (..))
import Island.Server.Env (Journal (..))
import Island.Server.HubService (HubClient (..), withHub)
import Island.Server.Roster (Trust, Verified (..), verifySigned)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire

heard :: Trust -> Journal -> TVar (Maybe Verified) -> Wire.SignedRoster -> IO Bool
heard trust journal held signed = do
  current <- readTVarIO held
  if fmap ((^. #roster) . (.signed)) current == Just (signed ^. #roster)
    then pure True
    else
      verifySigned trust current signed >>= \case
        Right verified -> do
          atomically (writeTVar held (Just verified))
          journal.write ("roster version " <> T.pack (show verified.roster.version) <> " accepted")
          pure True
        Left _ -> pure False

catchUp :: Trust -> Journal -> (T.Text, Int) -> TVar (Maybe Verified) -> IO ()
catchUp trust journal (host, port) held = withHub host port go
 where
  go remote = do
    current <- readTVarIO held
    batch <- (^. #rosters) <$> remote.history (defMessage & #after .~ maybe 0 (.roster.version) current)
    taken <- traverse (heard trust journal held) batch
    when (not (null batch) && and taken) (go remote)

pairDirectly :: (T.Text, Int) -> Wire.PairRequest -> IO Wire.PairResponse
pairDirectly (host, port) offer = withHub host port \remote -> (^. #answer) <$> remote.pair (defMessage & #offer .~ offer)
