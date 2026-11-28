module Island.Server.Served
  ( networkWith
  , servedNetwork
  , checkServed
  , inviteText
  ) where

import Control.Concurrent.STM (readTVarIO)
import Control.Exception (IOException, try)
import Control.Monad (unless)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.Maybe (fromMaybe)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Island.Core.Authority (Caller (..))
import Island.Core.Invite (Invitation (..), sweep)
import Island.Server.Caller (addressOf, callerOf)
import Island.Server.Config (Coordinator (..), Machine (..))
import Island.Server.Edge (Edge (..))
import Island.Server.Enrol (refuse, throttle)
import Island.Server.Env (Clock (..), Journal (..))
import Island.Server.Network (Invite (..), Network (..), NetworkError (..), describeNetworkError, encodeNetwork, networkDigest, readDeployment, renderInvite, requestToken)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire
import System.Directory (doesFileExist)
import System.FilePath ((</>))

networkWith :: Edge -> Rpc.Context -> Wire.NetworkRequest -> IO Wire.NetworkResponse
networkWith edge context request = do
  throttle edge (fromMaybe "unknown" (addressOf context))
  now <- edge.clock.now
  live <- sweep now <$> readTVarIO edge.invitations
  unless (any (\invitation -> requestToken invitation.code == request ^. #token) live) refuse
  served <- servedNetwork edge
  either (const refuse) (\(_, bytes) -> pure (defMessage & #network .~ bytes)) served

servedNetwork :: Edge -> IO (Either NetworkError (Network, ByteString.ByteString))
servedNetwork edge = case edge.config.network of
  Nothing -> pure (Left (Unreadable "no network descriptor is configured"))
  Just path ->
    try @IOException (readDeployment path) >>= \case
      Left problem -> pure (Left (Unreadable (T.pack (show problem))))
      Right (Left problem) -> edge.journal.write (describeNetworkError problem) >> pure (Left problem)
      Right (Right network) -> pure (Right (network, encodeNetwork network))

inviteText :: Edge -> Rpc.Context -> T.Text -> IO T.Text
inviteText edge context code = do
  caller <- callerOf edge context
  served <- if caller == Local then servedNetwork edge else pure (Left NotAnInvite)
  pure (either (const "") (\(network, bytes) -> renderInvite Invite{code, host = network.host, port = network.port, digest = networkDigest bytes}) served)

checkServed :: Coordinator -> IO (Either T.Text T.Text)
checkServed config = case config.network of
  Nothing -> pure (Right "no network descriptor is configured, so invitations name none")
  Just path ->
    doesFileExist path >>= \case
      False -> pure (Right ("no network descriptor at " <> T.pack path <> " yet, so invitations name none"))
      True ->
        readDeployment path >>= \case
          Left problem -> pure (Left (describeNetworkError problem))
          Right network -> do
            own <- ByteString.readFile (config.enrolmentKem </> "kem.pub")
            pure
              if network.edgeKem /= own || network.hubKey /= config.hub.publicKey || network.edgeKey /= config.edge.publicKey
                then Left "the network descriptor names other keys than this edge holds"
                else Right ("the network descriptor's digest is " <> TE.decodeUtf8 (Base16.encode (networkDigest (encodeNetwork network))))
