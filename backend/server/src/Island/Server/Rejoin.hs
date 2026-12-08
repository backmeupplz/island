module Island.Server.Rejoin
  ( Enrolling (..)
  , rejoinEdge
  ) where

import Control.Exception (throwIO)
import Control.Monad (void)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Island.Core.Rejoin (rejoinProof)
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.IslandService (EnrolmentClient (..))
import Island.Server.Pinned (Edgeward, withEdge)
import Island.Server.Wg (Wg (..), describeWgError)
import Lens.Family2 ((&), (.~))
import Peculiar.Rpc qualified as Rpc
import System.Timeout (timeout)

data Enrolling = Enrolling
  { host :: T.Text
  , port :: Int
  , edgeward :: Edgeward
  }

rejoinEdge :: Journal -> Wg -> T.Text -> T.Text -> T.Text -> T.Text -> Enrolling -> IO ()
rejoinEdge journal wg interface own edgeKey base enrolling = do
  outcome <- trySync do
    now <- systemClock.now
    proof <- either (throwIO . userError . show) pure (rejoinProof base own now)
    answered <- timeout 15_000_000 $ withEdge enrolling.edgeward enrolling.host enrolling.port \transport -> do
      let remote = Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 10)} transport :: EnrolmentClient
      void (remote.rejoin (defMessage & #publicKey .~ own & #issuedUnix .~ fromIntegral now & #proof .~ proof))
    maybe (throwIO (userError "the edge did not answer")) pure answered
    wg.setKey interface edgeKey base >>= either (throwIO . userError . T.unpack . describeWgError) pure
  journal.write (either (("the edge was not rejoined: " <>) . T.pack . show) (const "rejoined the edge on the base key") outcome)
