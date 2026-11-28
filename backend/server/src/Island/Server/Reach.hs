module Island.Server.Reach
  ( located
  , choose
  , route
  ) where

import Control.Concurrent.STM (atomically, modifyTVar', readTVarIO, writeTVar)
import Control.Monad (unless, when)
import Data.Either (fromRight)
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (for_)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Island.Core.Candidate (candidatesOf, chosen, ladderOf, step)
import Island.Core.Dump (Endpoint (..), renderEndpoint)
import Island.Core.Mesh (direct)
import Island.Server.Env (Clock (..), Journal (..), systemClock)
import Island.Server.HubService (HubClient (..), withHub)
import Island.Server.Kernel (localAddresses)
import Island.Server.Neighbours (Mesh (..), Tables (..), handshakes, neighbours, publicOf, report)
import Island.Server.Sightings (Sighting (..), sightingsOf, verifyDirectory)
import Island.Server.Wg (Wg (..))
import Lens.Family2 ((&), (.~), (^.))

located :: Mesh -> IO ()
located mesh = do
  addresses <- fromRight [] <$> localAddresses mesh.interface
  port <- eitherToMaybe <$> mesh.wg.listenPort mesh.interface
  let offered = foldMap (\at -> candidatesOf mesh.island (fromIntegral at) addresses) port
  atomically (writeTVar mesh.tables.addresses addresses)
  response <- uncurry withHub mesh.hub \remote -> remote.directory (defMessage & #candidates .~ [defMessage & #host .~ candidate.host & #port .~ fromIntegral candidate.port | candidate <- offered])
  now <- systemClock.now
  verifyDirectory mesh.signing now (response ^. #directory) >>= \case
    Nothing -> mesh.journal.write "the hub's directory did not verify"
    Just directory -> do
      let sightings = [sighting | sighting <- sightingsOf mesh.island directory, sighting.publicKey /= mesh.own]
      atomically do
        writeTVar mesh.tables.candidates (Map.fromList [(sighting.publicKey, sighting.candidates) | sighting <- sightings])
        writeTVar mesh.tables.taking (Map.fromList [(sighting.publicKey, sighting.endpoint) | sighting <- sightings, Map.member sighting.publicKey mesh.machines])
        modifyTVar' mesh.tables.endpoints (Map.union (Map.fromList [(sighting.publicKey, sighting.endpoint) | sighting <- sightings, Map.notMember sighting.publicKey mesh.machines]))

choose :: Mesh -> IO ()
choose mesh = do
  wanted <- neighbours mesh
  kept <- readTVarIO mesh.tables.pairs
  own <- readTVarIO mesh.tables.addresses
  local <- readTVarIO mesh.tables.candidates
  seen <- handshakes mesh
  now <- systemClock.now
  for_ (Map.keys (Map.restrictKeys wanted (Map.keysSet kept))) \peer -> do
    public <- publicOf mesh peer
    before <- Map.lookup peer <$> readTVarIO mesh.tables.trials
    let after = step now (sum (lookup peer seen)) (ladderOf own public (Map.findWithDefault [] peer local)) before
    atomically (modifyTVar' mesh.tables.trials (Map.alter (const after) peer))
    for_ after \trial -> when (fmap chosen before /= Just (chosen trial)) do
      report mesh (mesh.wg.setEndpoint mesh.interface peer (chosen trial) (Just 5))
      mesh.journal.write ("trying " <> peer <> " at " <> renderEndpoint (chosen trial))

route :: Mesh -> IO ()
route mesh = do
  wanted <- neighbours mesh
  kept <- readTVarIO mesh.tables.pairs
  let known = Map.restrictKeys wanted (Map.keysSet kept)
  seen <- handshakes mesh
  now <- systemClock.now
  let fresh = direct now [(key, handshake) | (key, handshake) <- seen, Map.member key known]
  current <- readTVarIO mesh.tables.routed
  for_ (Map.toList known) \(key, address) -> do
    let should = Set.member key fresh
    unless (should == Set.member key current) do
      report mesh (if should then mesh.wg.setRoute mesh.interface key address else mesh.wg.clearRoute mesh.interface key)
      mesh.journal.write ((if should then "direct to " else "through the hub to ") <> address)
  atomically (writeTVar mesh.tables.routed fresh)
