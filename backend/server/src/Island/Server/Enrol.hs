module Island.Server.Enrol
  ( enrolWith
  , networkWith
  , servedNetwork
  ) where

import Control.Concurrent (withMVar)
import Control.Concurrent.STM (atomically, modifyTVar', readTVar, readTVarIO, writeTVar)
import Control.Exception (IOException, try)
import Data.ByteString qualified as ByteString
import Control.Monad (unless, when)
import Data.Either.Extra (eitherToMaybe)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Address (Address, Pool (..), allocate, parseAddress, renderAddress)
import Island.Core.Invite (Attempt (..), Invitation (..), redeem, sweep)
import Island.Core.Keys (Enrolled (..), enrolled, seal, unseal)
import Island.Core.Mesh (label)
import Island.Core.Roster (Policy (..), printableName)
import Island.Server.Caller (addressOf)
import Island.Server.Config (Coordinator (..), Machine (..), Range (..))
import Island.Server.Edge (Edge (..), reconcileEdge)
import Island.Server.Env (Clock (..), Journal (..))
import Island.Server.Kem (Encapsulated (..), decapsulate)
import Island.Server.Messages (validKey)
import Island.Server.Network (Network, NetworkError (..), describeNetworkError, encodeNetwork, readDeployment, requestToken)
import Island.Server.Roster (Trust (..))
import Island.Server.Rotation (encapsulateOrFail)
import Island.Server.Store (Store (..), Stored (..))
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

enrolWith :: Edge -> Rpc.Context -> Wire.EnrolRequest -> IO Wire.EnrolResponse
enrolWith edge context request = do
  throttle edge (fromMaybe "unknown" (addressOf context))
  shared <- decapsulate edge.kem (request ^. #edgeKemCiphertext) >>= either (const refuse) pure
  secrets :: Wire.EnrolSecrets <- maybe refuse pure (unseal shared "island/v1 enrol request" (request ^. #sealed) >>= eitherToMaybe . decodeMessage)
  let key = secrets ^. #publicKey
      name = T.strip (secrets ^. #name)
  attempt <- case secrets ^. #maybe'invitation of
    Just (Wire.EnrolSecrets'Code code) -> pure (ByCode code)
    Just (Wire.EnrolSecrets'Pin pin) -> pure (ByPin pin)
    Nothing -> refuse
  labelled <- maybe refuse pure (label name)
  when (not (validKey key) || not (printableName name)) refuse
  encapsulated <- encapsulateOrFail edge (secrets ^. #kemPublicKey)
  keys <- either (const (Rpc.throwRpc Rpc.Internal "the edge could not derive keys")) pure (enrolled encapsulated.secret)
  now <- edge.clock.now
  redeemed <- atomically do
    (result, invitations) <- redeem now attempt <$> readTVar edge.invitations
    writeTVar edge.invitations invitations
    pure result
  either (const refuse) (const (pure ())) redeemed
  everyone <- edge.store.everyone
  when (Set.member key edge.trust.policy.reservedKeys || any (\stored -> stored.publicKey == key || label stored.name == Just labelled) everyone) refuse
  address <- either (const (Rpc.throwRpc Rpc.ResourceExhausted "the island has no free address")) pure (allocateFor edge everyone)
  let stored = Stored{publicKey = key, name, address = renderAddress address, hubKey = "", edgeKey = keys.edge, edgeBase = keys.edge, joined = now}
  withMVar edge.writing \_ -> edge.store.admit stored
  reconcileEdge edge
  atomically (modifyTVar' edge.generation (+ 1) >> modifyTVar' edge.neighbourhood (+ 1))
  edge.journal.write ("enrolled " <> labelled <> " at " <> stored.address)
  let response = membership edge stored & #kemCiphertext .~ encapsulated.ciphertext
  pure (defMessage & #sealed .~ seal shared "island/v1 enrol reply" (encodeMessage response))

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

refuse :: IO a
refuse = Rpc.throwRpc Rpc.PermissionDenied "enrolment refused"

throttle :: Edge -> T.Text -> IO ()
throttle edge source = do
  now <- edge.clock.now
  allowed <- atomically do
    seen <- readTVar edge.attempts
    let fresh = Map.filter (\(first, _) -> now - first < 600) seen
        (since, count) = Map.findWithDefault (now, 0) source fresh
    writeTVar edge.attempts (Map.insert source (since, count + 1) fresh)
    pure (count < 10)
  unless allowed (Rpc.throwRpc Rpc.ResourceExhausted "too many enrolment attempts; try again later")

allocateFor :: Edge -> [Stored] -> Either () Address
allocateFor edge everyone = do
  first <- maybe (Left ()) Right (parseAddress edge.config.pool.first)
  final <- maybe (Left ()) Right (parseAddress edge.config.pool.last)
  let taken =
        Set.fromList
          [ address
          | text <- edge.config.hub.address : edge.config.edge.address : fmap (.address) edge.config.machines <> fmap (.address) everyone
          , Just address <- [parseAddress text]
          ]
  either (const (Left ())) Right (allocate Pool{first, last = final} taken)

membership :: Edge -> Stored -> Wire.Membership
membership edge stored =
  defMessage
    & #address .~ stored.address
    & #prefix .~ fromIntegral edge.config.prefix
    & #dns .~ edge.config.dns
    & #hub
      .~ ( defMessage
             & #publicKey .~ edge.config.hub.publicKey
             & #allowedIps .~ [subnet edge]
         )
    & #edge
      .~ ( defMessage
             & #publicKey .~ edge.config.edge.publicKey
             & #host .~ edge.config.edgeHost
             & #port .~ fromIntegral edge.config.edgePort
             & #allowedIps .~ [edge.config.edge.address <> "/32"]
         )
    & #coordinator .~ edge.config.edge.address <> ":" <> T.pack (show edge.config.listen)

subnet :: Edge -> T.Text
subnet edge = case T.splitOn "." edge.config.hub.address of
  [a, b, c, _] -> T.intercalate "." [a, b, c, "0"] <> "/" <> T.pack (show edge.config.prefix)
  _ -> edge.config.hub.address <> "/32"
