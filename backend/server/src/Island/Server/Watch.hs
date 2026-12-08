module Island.Server.Watch
  ( Watched (..)
  , Stream (..)
  , Reported
  , directoryWith
  , watchDirectoryWith
  , watchedOf
  , streaming
  , stillReporting
  , changes
  , untilChanged
  , after
  , liveness
  ) where

import Control.Concurrent.STM (STM, TVar, atomically, modifyTVar', readTVar, readTVarIO, registerDelay, retry, writeTVar)
import Control.Monad (unless, (>=>))
import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Word (Word64)
import Island.Core.Dump (Endpoint)
import Island.Core.Mesh (direct)
import Island.Core.News qualified as News
import Island.Core.Roster (Admitted, Roster (..))
import Island.Core.Sampler (Sampled, Seen (..))
import Island.Server.Config (Agent (..), Service (..))
import Island.Server.Env (Clock (..), systemClock)
import Island.Server.Hub (Hub (..))
import Island.Server.Roster (Verified (..))
import Island.Server.Sampler (Sampler (..))
import Island.Server.Sightings (Drained (..), Sighting (..), View (..), directoryWith, limitedKeys, reportedBy, shownView, signedFor)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

type Reported = Map.Map T.Text ([Endpoint], ByteString.ByteString, Integer)

data Watched = Watched
  { members :: TVar [Admitted]
  , publicEndpoint :: TVar (Maybe (T.Text, Int))
  , candidates :: TVar Reported
  , links :: TVar Sampled
  , drainKeys :: TVar (Maybe (ByteString.ByteString, ByteString.ByteString))
  , current :: TVar (Maybe Verified)
  }

data Stream view = Stream
  { look :: IO view
  , isNews :: view -> view -> IO Bool
  , report :: IO ()
  , push :: view -> IO ()
  , quiet :: IO (TVar Bool)
  }

watchedOf :: Hub -> TVar (Maybe Verified) -> Watched
watchedOf hub current = Watched{members = hub.members, publicEndpoint = hub.publicEndpoint, candidates = hub.candidates, links = hub.sampler.sampled, drainKeys = hub.drainKeys, current}

watchDirectoryWith :: Hub -> TVar (Maybe Verified) -> Rpc.Context -> Wire.WatchDirectoryRequest -> (Wire.WatchDirectoryResponse -> IO ()) -> IO ()
watchDirectoryWith hub current context request send = do
  reporter <- reportedBy hub context (request ^. #candidates) (request ^. #start)
  streaming
    (watchedOf hub current)
    Stream
      { look = shownView hub current context reporter
      , isNews = \sent view -> (\reader -> News.isNews reader (glimpseOf sent) (glimpseOf view)) <$> readerFor hub reporter
      , report = stillReporting systemClock hub.candidates reporter
      , push = signedFor hub >=> \signed -> send (defMessage & #directory .~ signed)
      , quiet = after liveness
      }

streaming :: Watched -> Stream view -> IO ()
streaming watched stream = do
  before <- atomically (changes watched)
  first <- stream.look
  stream.report
  stream.push first
  stream.quiet >>= go first before
 where
  go sent before timer = do
    due <- untilChanged watched before timer
    now <- atomically (changes watched)
    view <- stream.look
    news <- if due then pure True else stream.isNews sent view
    if news
      then do
        stream.report
        stream.push view
        stream.quiet >>= go view now
      else go sent now timer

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

stillReporting :: Clock -> TVar Reported -> T.Text -> IO ()
stillReporting clock candidates reporter = do
  now <- clock.now
  atomically (modifyTVar' candidates (Map.adjust (\(offered, start, _) -> (offered, start, now)) reporter))

type Changes = ([Admitted], Maybe (T.Text, Int), Map.Map T.Text ([Endpoint], ByteString.ByteString), Maybe Word64, Map.Map T.Text (Maybe Endpoint, Bool), Maybe (ByteString.ByteString, ByteString.ByteString))

changes :: Watched -> STM Changes
changes watched = do
  members <- readTVar watched.members
  endpoint <- readTVar watched.publicEndpoint
  reported <- fmap (\(offered, start, _) -> (offered, start)) <$> readTVar watched.candidates
  version <- fmap (.roster.version) <$> readTVar watched.current
  links <- fmap (\seen -> (seen.endpoint, seen.alive)) <$> readTVar watched.links
  drained <- readTVar watched.drainKeys
  pure (members, endpoint, reported, version, links, drained)

untilChanged :: Watched -> Changes -> TVar Bool -> IO Bool
untilChanged watched before timer = atomically do
  now <- changes watched
  expired <- readTVar timer
  unless (now /= before || expired) retry
  pure expired

after :: Integer -> IO (TVar Bool)
after seconds = registerDelay (fromIntegral seconds * 1_000_000)

liveness :: Integer
liveness = 20
