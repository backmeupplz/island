module Island.Server.Machine
  ( Serving (..)
  , serveMachine
  ) where

import Control.Concurrent (MVar, forkIO, newEmptyMVar, readMVar, tryPutMVar)
import Control.Concurrent.Async (race)
import Control.Concurrent.STM (TVar, atomically, check, modifyTVar', newTVarIO, orElse, readTVar, readTVarIO, registerDelay, writeTVar)
import Control.Exception (throwIO)
import Control.Monad (forever, unless, void, when)
import Data.ByteString qualified as ByteString
import Data.Foldable (find, traverse_)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Candidate (Ladder (..), Trial (..), islandWith, restFor, tryFor)
import Island.Core.Roster (Roster (..))
import Island.Core.Sampler (concerning, revives)
import Island.Core.Streams (reopenAfter, reopensAtOnce)
import Island.Server.Catchup (catchUp, movedFrom)
import Island.Server.Config (Trusting (..))
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.HubService (HubClient (..), withHub, withHubWatching)
import Island.Server.Kernel (netlinkWg)
import Island.Server.MachinePairs (machineServer)
import Island.Server.Neighbours (Mesh (..), Tables (..), forget, newTables, prune, rollBack)
import Island.Server.Network (Network (..), NetworkMachine (..), decodeNetwork, describeNetworkError, encodeNetwork, loadNetwork, trustingOf)
import Island.Server.NetworkEvents (onNetworkEvents)
import Island.Server.Reach (choose, locate, offering, route)
import Island.Server.Roster (Verified (..), checkTrust)
import Island.Server.Sampler (Listener, Sampler, heard, keepSampling, listen, newSampler, untilKeyed)
import Island.Server.Serve (limited, running, stopSignal)
import Island.Server.Trust (trustOf)
import Island.Server.Watch (liveness)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc

data Serving = Serving
  { network :: FilePath
  , interface :: T.Text
  , keep :: [T.Text]
  , limited :: [T.Text]
  }

serveMachine :: Journal -> Serving -> IO ()
serveMachine journal serving = do
  stop <- stopSignal
  let go held = do
        network <- maybe (loadNetwork serving.network) (either (throwIO . userError . T.unpack . describeNetworkError) pure . decodeNetwork) held
        takePart journal serving stop network >>= traverse_ \bytes -> do
          journal.write "the roster names another network descriptor: taking part with it"
          go (Just bytes)
  go Nothing

takePart :: Journal -> Serving -> MVar () -> Network -> IO (Maybe ByteString.ByteString)
takePart journal serving stop network = do
  let trusting = trustingOf network
  either (throwIO . userError . T.unpack) pure (checkTrust trusting.lockKeys trusting.recoveryKey trusting.rosterDigest)
  own <- untilKeyed journal netlinkWg serving.interface
  address <- maybe (throwIO (userError "this machine's WireGuard key is not among the network's machines")) (pure . (.address)) (find (\machine -> machine.publicKey == own) network.machines)
  tables <- newTables
  let port = fromIntegral network.deliverPort
      hub = (network.hubAddress, port)
      trust = trustOf trusting
      mesh =
        Mesh
          { journal
          , wg = netlinkWg
          , interface = serving.interface
          , own
          , hubKey = network.hubKey
          , remote = Nothing
          , signing = network.hubSigning
          , trust
          , hub
          , fixed = network.hubKey : network.edgeKey : fmap (.publicKey) network.machines <> serving.keep
          , island = islandWith network.hubAddress (fromIntegral network.prefix)
          , machines = Map.empty
          , limited = Set.fromList serving.limited
          , tables
          }
  forget mesh
  journal.write ("taking part in direct links as " <> address <> ", always reachable through the hub")
  local <- newEmptyMVar
  moved <- newIORef Nothing
  sampler <- newSampler
  routing <- listen sampler
  changed <- newTVarIO False
  news <- newTVarIO False
  void (forkIO (readMVar stop >> void (tryPutMVar local ())))
  running
    local
    [Rpc.serveEndpoints (limited local Rpc.defaultSettings{Rpc.host = address, Rpc.port = port}) [Rpc.endpoint (machineServer mesh)]]
    [ keepSampling systemClock journal netlinkWg serving.interface sampler
    , onNetworkEvents journal (atomically (writeTVar changed True))
    , watchDirectory mesh sampler changed news
    , keepRouting mesh routing news
    , movedFrom tables.roster (encodeNetwork network) >>= \bytes -> writeIORef moved (Just bytes) >> void (tryPutMVar local ())
    ]
  forget mesh
  journal.write "left direct links: every neighbour goes through the hub again"
  readIORef moved

{- | Home's directory stream: opened on start, and again with this machine's new candidates on every network event.
A stream that served and lasted is opened again at once; one that served nothing asks Hub.Directory once (a hub
without the stream) and waits for the link to the hub to come alive or move, or for a network event. The one
backstop, logged, is reopenAfter seconds.
-}
watchDirectory :: Mesh -> Sampler -> TVar Bool -> TVar Bool -> IO ()
watchDirectory mesh sampler changed news = forever do
  atomically (writeTVar changed False)
  offered <- offering mesh
  served <- newTVarIO (0 :: Int)
  opened <- systemClock.now
  let taken signed =
        locate mesh signed >>= traverse_ \directory -> do
          held <- readTVarIO mesh.tables.roster
          when (maybe 0 (.roster.version) held < directory ^. #rosterVersion) do
            trySync (catchUp mesh.trust mesh.journal mesh.hub Nothing mesh.tables.roster) >>= either (\failure -> mesh.journal.write ("the roster was not read: " <> T.pack (show failure))) pure
          atomically (writeTVar news True)
      stream = uncurry withHubWatching mesh.hub \hub -> hub.watchDirectory (defMessage & #candidates .~ offered & #start .~ mesh.tables.start) \response -> atomically (modifyTVar' served (+ 1)) >> taken (response ^. #directory)
      once = uncurry withHub mesh.hub \hub -> hub.directory (defMessage & #candidates .~ offered & #start .~ mesh.tables.start) >>= taken . (^. #directory)
  outcome <- race (atomically (readTVar changed >>= check)) (race (quiet served) (trySync stream))
  closed <- systemClock.now
  healthy <- (> 0) <$> readTVarIO served
  case outcome of
    Left () -> mesh.journal.write "the network changed: opening home's directory stream again"
    Right ended -> do
      mesh.journal.write ("home's directory stream ended: " <> either (const "it went quiet") (either (T.pack . show) (const "closed")) ended)
      unless (reopensAtOnce healthy (closed - opened)) do
        listener <- listen sampler
        unless healthy (trySync once >>= either (\failure -> mesh.journal.write ("the hub's directory was not read: " <> T.pack (show failure))) pure)
        backstop <- registerDelay (fromIntegral reopenAfter * 1_000_000)
        let waiting =
              atomically ((Just <$> heard listener) `orElse` (Nothing <$ (readTVar changed >>= check)) `orElse` (Just [] <$ (readTVar backstop >>= check))) >>= \case
                Just [] -> mesh.journal.write "no news of the link to the hub or the network; opening home's directory stream again"
                Just transitions | not (any (\transition -> concerning mesh.hubKey transition && revives transition) transitions) -> waiting
                _ -> pure ()
        waiting

-- | Stream liveness: the hub speaks at least every liveness seconds, so three times that in silence means it is gone.
quiet :: TVar Int -> IO ()
quiet served = do
  seen <- readTVarIO served
  timer <- registerDelay (fromIntegral (3 * liveness) * 1_000_000)
  spoke <- atomically ((True <$ (readTVar served >>= check . (/= seen))) `orElse` (False <$ (readTVar timer >>= check)))
  when spoke (quiet served)

{- | Re-routes when the sampler publishes a transition or the directory brings news. The only waits are deadlines the
tables hold: a candidate's trial running out, and a new key that no handshake followed; neither is a fixed interval.
-}
keepRouting :: Mesh -> Listener -> TVar Bool -> IO ()
keepRouting mesh listener news = forever do
  atomically (writeTVar news False)
  trySync (prune mesh >> route mesh >> choose mesh >> rollBack mesh) >>= either (mesh.journal.write . T.pack . show) pure
  now <- systemClock.now
  trials <- readTVarIO mesh.tables.trials
  pending <- readTVarIO mesh.tables.pending
  let due = [at | at <- fmap (dueOf now) (Map.elems trials) <> [moment + 181 - now | (_, moment, _) <- Map.elems pending], at > 0]
  deadline <- case due of
    [] -> newTVarIO False
    first : rest -> registerDelay (fromIntegral (foldr min first rest) * 1_000_000)
  atomically (void (heard listener) `orElse` (readTVar news >>= check) `orElse` (readTVar deadline >>= check))
 where
  dueOf now trial = trial.since + (if trial.index >= length trial.ladder.tries then restFor else tryFor) - now
