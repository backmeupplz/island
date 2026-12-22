-- | A device whose internet traffic leaves the island through an exit: the peer that carries it, the rules and the names.
module Island.Server.Outward
  ( Choice (..)
  , Outward (..)
  , outward
  , carrierOf
  , endOutward
  ) where

import Control.Concurrent.STM (readTVarIO)
import Control.Exception (IOException, catch, throwIO, try)
import Control.Monad (when)
import Data.Foldable (find, for_)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, maybeToList)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Candidate (within)
import Island.Core.Exit (everywhere, everywhereV6, networkRanges, without)
import Island.Core.WireGuard (Allowed (..), IpAddress (..))
import Island.Server.Env (Journal (..))
import Island.Server.Kernel (addressesOf, edgeOutside, keepInside, letOut, parseIp)
import Island.Server.Neighbours (Mesh (..), Tables (..), report)
import Island.Server.Tagged (Remote (..))
import Island.Server.Wg (Wg (..))
import Lens.Family2 ((^.))
import Proto.Island.V1.Island qualified as Wire
import System.Directory (findExecutable)
import System.Exit (ExitCode (..))
import System.Process (readProcessWithExitCode)

data Choice = Choice
  { exit :: T.Text
  -- ^ Its name or its island address.
  , lan :: Bool
  -- ^ Whether the network the device is on keeps its private ranges.
  }

{- | The peer that carries the internet to an exit: the exit itself on a fresh direct link, the hub when it is the exit or
forwards to it, and otherwise nobody.
-}
carrierOf :: (T.Text, T.Text) -> Map.Map T.Text T.Text -> Set.Set T.Text -> Wire.Exit -> Maybe T.Text
carrierOf (hubAddress, hubKey) machines direct exit
  | exit ^. #address == hubAddress = Just hubKey
  | Just (key, _) <- find ((== exit ^. #address) . snd) (Map.toList (Map.restrictKeys machines direct)) = Just key
  | exit ^. #throughHub = Just hubKey
  | otherwise = Nothing

-- | A device's hold on its internet, and what keeps it.
data Outward = Outward
  { edge :: [IpAddress]
  -- ^ The edge's public addresses, which stay outside.
  , pass :: IO ()
  -- ^ Moves the internet and the names to the peer that carries the chosen exit at the moment.
  , again :: IO ()
  -- ^ The network changed: the next pass sets the names anew, and an edge not found before is looked for.
  }

{- | Holds the device's internet inside the island from now on, or fails. The edge stays outside on its enrolment port.
While nobody carries the exit, the internet goes nowhere.
-}
outward :: Mesh -> Maybe (T.Text, Int) -> Choice -> IO Outward
outward mesh enrolment choice = do
  found <- lookedUp
  edges <- newIORef found
  shown <- newIORef Nothing
  hold found Nothing >>= either (throwIO . userError . T.unpack . unheld) pure
  names mesh (toResolver (fst mesh.hub))
  let pass = do
        exits <- readTVarIO mesh.tables.exits
        direct <- readTVarIO mesh.tables.routed
        let chosen = find (\exit -> choice.exit `elem` [exit ^. #name, exit ^. #address] && Just (exit ^. #address) /= fmap (.host) mesh.remote) exits
            carrier = chosen >>= carrierOf (fst mesh.hub, mesh.hubKey) mesh.machines direct
            resolver = fromMaybe (fst mesh.hub) (chosen >>= \exit -> find (not . T.null) [exit ^. #resolver])
        named <- parseIp resolver
        known <- readIORef edges
        hold known named >>= either (mesh.journal.write . unheld) pure
        report mesh (mesh.wg.carry mesh.interface (filter inIsland) [prefix | prefix@Allowed{address = V4 _} <- internet named] carrier)
        before <- readIORef shown
        when (before /= Just (carrier, resolver)) do
          writeIORef shown (Just (carrier, resolver))
          mesh.journal.write case (chosen, carrier) of
            (Nothing, _) -> "no internet: the hub has offered no exit " <> choice.exit
            (_, Nothing) -> "no internet: the hub does not forward to the exit " <> choice.exit <> " and there is no direct link to it"
            (_, Just key) -> "internet through the exit " <> choice.exit <> (if key == mesh.hubKey then ", by the hub" else ", straight")
          when (fmap snd before /= Just resolver) (names mesh (toResolver resolver))
      again = do
        known <- readIORef edges
        when (null known) (lookedUp >>= writeIORef edges)
        writeIORef shown Nothing
  pure Outward{edge = found, pass, again}
 where
  -- With an earlier run's hold still in force the name may not resolve; the address it left outside is the edge's.
  lookedUp = flip foldMap enrolment \(at, _) ->
    addressesOf at `catch` \(failure :: IOException) -> do
      kept <- edgeOutside
      when (null kept) (mesh.journal.write ("the edge's address was not found, so it is rejoined through the exit alone: " <> T.pack (show failure)))
      pure kept
  hold known named = keepInside mesh.interface [(alone address, fromIntegral port) | (_, port) <- maybeToList enrolment, address <- known] (mesh.island : internet named)
  unheld failure = "the internet is not held inside the island: " <> T.pack (show failure)
  alone address = Allowed{address, prefix = case address of V4 _ -> 32; V6 _ -> 128}
  internet named =
    let outside = [range | choice.lan, range <- networkRanges]
        open = foldMap (`without` outside) [everywhere, everywhereV6]
     in open <> [alone address | address@(V4 _) <- maybeToList named, not (any (`within` address) (mesh.island : open))]
  inIsland entry = entry.prefix >= mesh.island.prefix && within mesh.island entry.address
  toResolver resolver = [["dns", mesh.interface, resolver], ["domain", mesh.interface, "~."], ["default-route", mesh.interface, "true"]]

-- | Takes back what an earlier run with an exit left, and touches nothing when none did.
endOutward :: Mesh -> IO ()
endOutward mesh =
  letOut >>= \case
    Right True -> do
      report mesh (mesh.wg.carry mesh.interface (filter \entry -> entry.prefix >= mesh.island.prefix && within mesh.island entry.address) [] Nothing)
      names mesh [["revert", mesh.interface]]
      mesh.journal.write "no exit is chosen any more: the internet goes out of this device's own network"
    Right False -> pure ()
    Left failure -> mesh.journal.write ("what an exit left could not be read: " <> T.pack (show failure))

names :: Mesh -> [[T.Text]] -> IO ()
names mesh steps =
  findExecutable "resolvectl" >>= \case
    Nothing -> mesh.journal.write "resolvectl is not on this machine: names stay with the resolver it is set to"
    Just tool -> for_ steps \arguments ->
      try @IOException (readProcessWithExitCode tool (fmap T.unpack arguments) "") >>= \case
        Right (ExitSuccess, _, _) -> pure ()
        outcome -> mesh.journal.write ("the resolver was not set: " <> T.pack (either show (\(_, _, err) -> err) outcome))
