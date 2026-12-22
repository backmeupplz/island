module Island.Server.Machine
  ( Serving (..)
  , serveMachine
  ) where

import Control.Concurrent (MVar, forkIO, newEmptyMVar, newMVar, readMVar, threadDelay, tryPutMVar)
import Control.Concurrent.STM (atomically, newTVarIO, writeTVar)
import Control.Exception (throwIO)
import Control.Monad.Extra (eitherM, forever, void, when)
import Data.ByteString qualified as ByteString
import Data.Foldable (find, traverse_)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Candidate (islandWith)
import Island.Core.Exit (closed)
import Island.Server.Catchup (movedFrom)
import Island.Server.Config (Range (..), Trusting (..))
import Island.Server.Env (Journal (..), systemClock)
import Island.Server.Exits (forwarding, keepForwarding, keepOffering)
import Island.Server.Kernel (netlinkWg)
import Island.Server.MachineEvents (keepRouting, watchDirectory)
import Island.Server.MachinePairs (machineServer)
import Island.Server.Neighbours (Mesh (..), Tables (..), forget, newTables)
import Island.Server.Network (Network (..), NetworkMachine (..), decodeNetwork, describeNetworkError, encodeNetwork, loadNetwork, trustingOf)
import Island.Server.NetworkEvents (onNetworkEvents)
import Island.Server.Roster (checkTrust)
import Island.Server.Sampler (keepSampling, listen, newSampler, untilKeyed)
import Island.Server.Serve (limited, running, stopSignal)
import Island.Server.Trust (trustOf)
import Island.Server.Wg (serialized)
import Peculiar.Rpc qualified as Rpc

data Serving = Serving
  { network :: FilePath
  , interface :: T.Text
  , keep :: [T.Text]
  , limited :: [T.Text]
  , exit :: Bool
  , resolver :: Maybe T.Text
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
  -- Routing and the machine's own server change the same peers; one change at a time, so a restarted peer undoes no
  -- other change.
  kernel <- (`serialized` netlinkWg) <$> newMVar ()
  let port = fromIntegral network.deliverPort
      hub = (network.hubAddress, port)
      trust = trustOf trusting
      mesh =
        Mesh
          { journal
          , wg = kernel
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
  let refused = throwIO . userError . T.unpack
      described = forwarding serving.interface (network.hubAddress, fromIntegral network.prefix) (Range network.poolFirst network.poolLast) serving.resolver
  offered <- if serving.exit then Just <$> either refused pure described else pure Nothing
  eitherM refused pure (keepForwarding offered)
  when serving.exit (journal.write "an exit: members' internet traffic leaves here")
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
    , -- A network change reopens home's directory stream with the new candidates, and could make a failed call succeed.
      onNetworkEvents journal (atomically (writeTVar changed True >> writeTVar news True))
    , watchDirectory mesh sampler changed news
    , keepRouting mesh routing news
    , maybe (forever (threadDelay maxBound)) (keepOffering journal) offered
    , movedFrom tables.roster (encodeNetwork network) >>= \bytes -> writeIORef moved (Just bytes) >> void (tryPutMVar local ())
    ]
  forget mesh
  -- The kernel forwards without this command too, so the table stays, closed, until it runs without being an exit.
  void (keepForwarding (closed <$> offered))
  journal.write "left direct links: every neighbour goes through the hub again"
  readIORef moved
