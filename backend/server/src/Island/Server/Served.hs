module Island.Server.Served
  ( networkWith
  , servedNetwork
  , approvedNetwork
  , configuredOffer
  , announceOffer
  , offerNetworkWith
  , checkServed
  , inviteText
  ) where

import Control.Concurrent.STM (atomically, modifyTVar', readTVarIO)
import Control.Exception (IOException, try)
import Control.Monad (unless, when)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.Foldable (for_)
import Data.Maybe (fromMaybe)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Island.Core.Authority (Caller (..), Need (..))
import Island.Core.Invite (Invitation (..), sweep)
import Island.Core.Roster (Roster (..))
import Island.Server.Caller (addressOf, callerOf, require)
import Island.Server.Config (Coordinator (..), Machine (..))
import Island.Server.Edge (Edge (..))
import Island.Server.Enrol (refuse, throttle)
import Island.Server.Env (Clock (..), Journal (..))
import Island.Server.Network (Invite (..), Network (..), NetworkError (..), changesBetween, content, decodeNetwork, describeNetworkError, encodeNetwork, following, networkDigest, readDeployment, renderInvite, requestToken)
import Island.Server.Roster (Verified (..))
import Island.Server.Store (Store (..))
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
  named <- if ByteString.null (request ^. #digest) then pure Nothing else edge.store.networkBy (request ^. #digest)
  served <- maybe (fmap snd <$> servedNetwork edge) (pure . Right) named
  either (const refuse) (\bytes -> pure (defMessage & #network .~ bytes)) served

configuredNetwork :: Edge -> IO (Either NetworkError Network)
configuredNetwork edge = case edge.config.network of
  Nothing -> pure (Left (Unreadable "no network descriptor is configured"))
  Just path ->
    try @IOException (readDeployment path) >>= \case
      Left problem -> pure (Left (Unreadable (T.pack (show problem))))
      Right (Left problem) -> edge.journal.write (describeNetworkError problem) >> pure (Left problem)
      Right (Right network) -> pure (Right network)

approvedNetwork :: Edge -> IO (Either NetworkError ByteString.ByteString)
approvedNetwork edge =
  readTVarIO edge.roster >>= \case
    Nothing -> fmap encodeNetwork <$> configuredNetwork edge
    Just verified
      | not (ByteString.null verified.roster.network) ->
          edge.store.networkBy verified.roster.network >>= \case
            Just bytes -> pure (Right bytes)
            Nothing -> pure (maybe (Left (Unreadable "the approved network descriptor is not held here")) Right verified.descriptor)
      | otherwise ->
          edge.store.firstNetwork >>= \case
            Just bytes -> pure (Right bytes)
            Nothing -> do
              configured <- fmap encodeNetwork <$> configuredNetwork edge
              for_ configured \bytes -> do
                edge.store.keepNetwork True (networkDigest bytes) bytes
                edge.journal.write "the configured network descriptor is the island's first: from now on a change to it waits for two trusted devices"
              pure configured

servedNetwork :: Edge -> IO (Either NetworkError (Network, ByteString.ByteString))
servedNetwork edge = (>>= \bytes -> (,bytes) <$> decodeNetwork bytes) <$> approvedNetwork edge

configuredOffer :: Edge -> IO (Maybe ByteString.ByteString)
configuredOffer edge =
  readTVarIO edge.roster >>= \case
    Nothing -> pure Nothing
    Just _ -> do
      approved <- approvedNetwork edge
      configured <- configuredNetwork edge
      pure case (approved, configured) of
        (Right bytes, Right network)
          | Right held <- decodeNetwork bytes
          , content held /= content network ->
              Just (following bytes network)
        _ -> Nothing

announceOffer :: Edge -> IO ()
announceOffer edge = do
  offered <- configuredOffer edge
  approved <- approvedNetwork edge
  for_ offered \bytes -> do
    edge.journal.write ("the configured network descriptor differs from the approved one, so it is offered as " <> TE.decodeUtf8 (Base16.encode (networkDigest bytes)) <> " and waits for two trusted devices to approve it; until then devices keep the approved one")
    case (approved >>= decodeNetwork, decodeNetwork bytes) of
      (Right before, Right after) -> for_ (changesBetween before after) \line -> edge.journal.write ("  " <> line)
      _ -> pure ()

offerNetworkWith :: Edge -> Rpc.Context -> Wire.OfferNetworkRequest -> IO Wire.OfferNetworkResponse
offerNetworkWith edge context request = do
  require edge ApprovedOnly context
  let bytes = request ^. #network
  network <- either (const (Rpc.throwRpc Rpc.InvalidArgument "not a network descriptor")) pure (decodeNetwork bytes)
  approved <- approvedNetwork edge
  let same = any (\held -> fmap content (decodeNetwork held) == Right (content network)) approved
  when (ByteString.length bytes > 65536) (Rpc.throwRpc Rpc.InvalidArgument "the network descriptor is too large")
  unless same do
    atomically (modifyTVar' edge.offeredNetworks (\offered -> take 4 (bytes : filter (/= bytes) offered)))
    edge.journal.write "a member offered a network descriptor; it waits for two trusted devices to approve it"
  pure defMessage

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
                else Right ("the configured network descriptor's digest is " <> TE.decodeUtf8 (Base16.encode (networkDigest (encodeNetwork network))))
