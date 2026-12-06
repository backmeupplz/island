module Island.Server.Machine
  ( Serving (..)
  , serveMachine
  ) where

import Control.Concurrent (MVar, forkIO, newEmptyMVar, readMVar, threadDelay, tryPutMVar)
import Control.Exception (throwIO)
import Control.Monad (forever, replicateM_, void)
import Data.ByteString qualified as ByteString
import Data.Foldable (find, traverse_)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Candidate (islandWith)
import Island.Server.Catchup (catchUp, movedFrom)
import Island.Server.Config (Trusting (..))
import Island.Server.Env (Journal (..), trySync)
import Island.Server.Kernel (netlinkWg)
import Island.Server.MachinePairs (machineServer)
import Island.Server.Neighbours (Mesh (..), Tables (..), forget, newTables, prune, rollBack)
import Island.Server.Network (Network (..), NetworkMachine (..), decodeNetwork, describeNetworkError, encodeNetwork, loadNetwork, trustingOf)
import Island.Server.Reach (choose, located, route)
import Island.Server.Roster (checkTrust)
import Island.Server.Serve (limited, running, stopSignal)
import Island.Server.Trust (trustOf)
import Island.Server.Wg (Wg (..), describeWgError)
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
  own <- untilKnown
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
      every seconds action = forever (trySync action >>= either (journal.write . T.pack . show) pure >> threadDelay (seconds * 1_000_000))
  forget mesh
  journal.write ("taking part in direct links as " <> address <> ", always reachable through the hub")
  local <- newEmptyMVar
  moved <- newIORef Nothing
  void (forkIO (readMVar stop >> void (tryPutMVar local ())))
  running
    local
    [Rpc.serveEndpoints (limited local Rpc.defaultSettings{Rpc.host = address, Rpc.port = port}) [Rpc.endpoint (machineServer mesh)]]
    [ every 30 (catchUp trust journal hub Nothing tables.roster)
    , every 10 (located mesh)
    , every 1 (prune mesh >> route mesh >> choose mesh >> replicateM_ 4 (threadDelay 1_000_000 >> route mesh))
    , every 15 (rollBack mesh)
    , movedFrom tables.roster (encodeNetwork network) >>= \bytes -> writeIORef moved (Just bytes) >> void (tryPutMVar local ()) >> forever (threadDelay maxBound)
    ]
  forget mesh
  journal.write "left direct links: every neighbour goes through the hub again"
  readIORef moved
 where
  untilKnown =
    netlinkWg.ownKey serving.interface >>= \case
      Right key | not (T.null key) -> pure key
      Right _ -> journal.write "the interface has no key yet" >> threadDelay 5_000_000 >> untilKnown
      Left failure -> journal.write (describeWgError failure) >> threadDelay 5_000_000 >> untilKnown
