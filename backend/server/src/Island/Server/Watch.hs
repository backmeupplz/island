module Island.Server.Watch
  ( watchDirectoryWith
  , keepSampling
  , changes
  , untilChanged
  , after
  , liveness
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.STM (STM, TVar, atomically, modifyTVar', readTVar, readTVarIO, registerDelay, retry, writeTVar)
import Control.Monad (forever, unless, when)
import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Word (Word64)
import Island.Core.Dump (Endpoint, PeerState (..))
import Island.Core.Mesh (direct, fresh)
import Island.Core.News qualified as News
import Island.Core.Roster (Admitted, Roster (..))
import Island.Server.Config (Agent (..), AgentDrain (..), Service (..))
import Island.Server.DrainFiles (drainPublic)
import Island.Server.Env (Clock (..), systemClock)
import Island.Server.Hub (Hub (..))
import Island.Server.Roster (Verified (..))
import Island.Server.Sightings (Drained (..), Sighting (..), View (..), limitedKeys, reportedBy, shownView, signedFor)
import Island.Server.Wg (Wg (..))
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

watchDirectoryWith :: Hub -> TVar (Maybe Verified) -> Rpc.Context -> Wire.WatchDirectoryRequest -> (Wire.WatchDirectoryResponse -> IO ()) -> IO ()
watchDirectoryWith hub current context request send = do
  reporter <- reportedBy hub context (request ^. #candidates) (request ^. #start)
  let shown = shownView hub current context reporter
      push view = signedFor hub view >>= \signed -> send (defMessage & #directory .~ signed)
      go sent before timer = do
        due <- untilChanged hub current before timer
        now <- atomically (changes hub current)
        view <- shown
        reader <- readerFor hub reporter
        if due || News.isNews reader (glimpseOf sent) (glimpseOf view)
          then do
            stillReporting hub reporter
            push view
            after liveness >>= go view now
          else go sent now timer
  before <- atomically (changes hub current)
  first <- shown
  push first
  after liveness >>= go first before

readerFor :: Hub -> T.Text -> IO News.Reader
readerFor hub me = do
  members <- readTVarIO hub.members
  pure News.Reader{News.hub = hub.own, News.limited = limitedKeys (fromMaybe Map.empty hub.config.limited) members, News.me = me}

glimpseOf :: View -> News.Glimpse
glimpseOf view =
  News.Glimpse
    { News.seen = [News.Partner{News.publicKey = sighting.publicKey, News.endpoint = sighting.endpoint, News.candidates = sighting.candidates, News.start = sighting.start} | sighting <- view.seen]
    , News.alive = direct view.issued view.heard
    , News.version = view.version
    , News.hubAt = view.hub
    , News.near = view.near
    , News.services = [(service.address, service.name, service.url) | service <- view.services]
    , News.drain = fmap (\drained -> (drained.url, drained.agreement, drained.kem)) view.drain
    }

stillReporting :: Hub -> T.Text -> IO ()
stillReporting hub reporter = do
  now <- systemClock.now
  atomically (modifyTVar' hub.candidates (Map.adjust (\(offered, start, _) -> (offered, start, now)) reporter))

type Changes = ([Admitted], Maybe (T.Text, Int), Map.Map T.Text ([Endpoint], ByteString.ByteString), Maybe Word64, Map.Map T.Text (Maybe Endpoint, Bool), Maybe (ByteString.ByteString, ByteString.ByteString))

changes :: Hub -> TVar (Maybe Verified) -> STM Changes
changes hub current = do
  members <- readTVar hub.members
  endpoint <- readTVar hub.publicEndpoint
  reported <- fmap (\(offered, start, _) -> (offered, start)) <$> readTVar hub.candidates
  version <- fmap (.roster.version) <$> readTVar current
  links <- readTVar hub.links
  drained <- readTVar hub.drainKeys
  pure (members, endpoint, reported, version, links, drained)

untilChanged :: Hub -> TVar (Maybe Verified) -> Changes -> TVar Bool -> IO Bool
untilChanged hub current before timer = atomically do
  now <- changes hub current
  expired <- readTVar timer
  unless (now /= before || expired) retry
  pure expired

after :: Integer -> IO (TVar Bool)
after seconds = registerDelay (fromIntegral seconds * 1_000_000)

keepSampling :: Hub -> IO ()
keepSampling hub = forever do
  now <- systemClock.now
  hub.wg.peers hub.config.interface >>= \case
    Left _ -> pure ()
    Right states -> do
      let links = Map.fromList [(state.publicKey, (state.endpoint, fresh now state.latestHandshake)) | state <- states]
      atomically (readTVar hub.links >>= \held -> when (held /= links) (writeTVar hub.links links))
  drained <- maybe (pure Nothing) (drainPublic . (.keys)) hub.config.drain
  atomically (readTVar hub.drainKeys >>= \held -> when (held /= drained) (writeTVar hub.drainKeys drained))
  threadDelay 2_000_000

liveness :: Integer
liveness = 20
