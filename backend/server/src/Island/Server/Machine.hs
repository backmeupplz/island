module Island.Server.Machine
  ( Serving (..)
  , serveMachine
  ) where

import Control.Concurrent (threadDelay)
import Control.Exception (throwIO)
import Control.Monad (forever)
import Data.Foldable (find)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Island.Core.Candidate (islandWith)
import Island.Server.Catchup (catchUp)
import Island.Server.Config (Trusting (..))
import Island.Server.Env (Journal (..), trySync)
import Island.Server.Kernel (netlinkWg)
import Island.Server.MachinePairs (machineServer)
import Island.Server.Neighbours (Mesh (..), Tables (..), forget, newTables, prune, rollBack)
import Island.Server.Network (Network (..), NetworkMachine (..), loadNetwork, trustingOf)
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
  }

serveMachine :: Journal -> Serving -> IO ()
serveMachine journal serving = do
  network <- loadNetwork serving.network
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
          , tables
          }
      every seconds action = forever (trySync action >>= either (journal.write . T.pack . show) pure >> threadDelay (seconds * 1_000_000))
  forget mesh
  journal.write ("taking part in direct links as " <> address <> ", always reachable through the hub")
  stop <- stopSignal
  running
    stop
    [Rpc.serveEndpoints (limited stop Rpc.defaultSettings{Rpc.host = address, Rpc.port = port}) [Rpc.endpoint (machineServer mesh)]]
    [ every 30 (catchUp trust journal hub tables.roster)
    , every 30 (located mesh)
    , every 5 (prune mesh >> route mesh >> choose mesh)
    , every 15 (rollBack mesh)
    ]
  forget mesh
  journal.write "left direct links: every neighbour goes through the hub again"
 where
  untilKnown =
    netlinkWg.ownKey serving.interface >>= \case
      Right key | not (T.null key) -> pure key
      Right _ -> journal.write "the interface has no key yet" >> threadDelay 5_000_000 >> untilKnown
      Left failure -> journal.write (describeWgError failure) >> threadDelay 5_000_000 >> untilKnown
