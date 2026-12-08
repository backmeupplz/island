module Island.Server.Edge
  ( Edge (..)
  , Pending (..)
  , Party (..)
  , Offer (..)
  , Capabilities (..)
  , newEdge
  , reconcileEdge
  , watchSightings
  , keepHealing
  , keepReconciled
  , trustOf
  ) where

import Control.Concurrent (MVar, newMVar, threadDelay, withMVar)
import Control.Concurrent.STM (TMVar, TVar, atomically, modifyTVar', newTVarIO, readTVar, readTVarIO, writeTVar)
import Control.Monad (forever, void, when, (>=>))
import Data.ByteString qualified as ByteString
import Data.Foldable (find, for_)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word64)
import Island.Core.Address (Address (..), Pool (..), parseAddress)
import Island.Core.Dump (Endpoint, PeerState (..))
import Island.Core.Hub (Sighting, hubEndpoint, observe)
import Island.Core.Invite (Invitations)
import Island.Core.Peers (Plan (..), Wanted (..), plan)
import Island.Core.Roster (Policy (..))
import Island.Core.Sampler (Transition (..), concerning)
import Island.Core.Streams (Streams, noStreams)
import Island.Server.Config (Coordinator (..), Machine (..), Range (..))
import Island.Server.Env (Clock (..), Journal (..))
import Island.Server.Kem (Decapsulation)
import Island.Server.Random (Random)
import Island.Server.Roster (Trust (..), Verified, digestOf, lockKeyOf)
import Island.Server.Sampler (Listener, Sampler (..), heard, newSampler)
import Island.Server.Store (Store (..), Stored (..))
import Island.Server.Wg (Wg (..), describeWgError)
import Proto.Island.V1.Island qualified as Wire

data Edge = Edge
  { config :: Coordinator
  , clock :: Clock
  , journal :: Journal
  , wg :: Wg
  , store :: Store
  , random :: Random
  , trust :: Trust
  , invitations :: TVar Invitations
  , sighting :: TVar (Maybe Sighting)
  , generation :: TVar Int
  , endpoints :: TVar (Map.Map T.Text Endpoint)
  , neighbourhood :: TVar Int
  , rotations :: TVar (Map.Map T.Text Pending)
  , confirmed :: TVar (Map.Map T.Text Word64)
  , roster :: TVar (Maybe Verified)
  , offers :: TVar (Map.Map Word64 Offer)
  , proposal :: TVar (Maybe Wire.SignedRoster)
  , offeredNetworks :: TVar [ByteString.ByteString]
  , directory :: TVar (Maybe Wire.SignedDirectory)
  , attempts :: TVar (Map.Map T.Text (Integer, Int))
  , streams :: TVar Streams
  , writing :: MVar ()
  , hubBase :: Maybe T.Text
  , kem :: Decapsulation
  , sampler :: Sampler
  }

data Pending = Pending
  { rotation :: !Word64
  , key :: !T.Text
  , expires :: !Integer
  }

data Offer = Offer
  { offer :: !Word64
  , from :: !T.Text
  , to :: !T.Text
  , kemPublic :: !ByteString.ByteString
  , proof :: !ByteString.ByteString
  , issued :: !Int64
  , answer :: !(TMVar Wire.AnswerRequest)
  }

data Party
  = MemberParty Stored
  | HubParty

data Capabilities = Capabilities
  { clock :: Clock
  , journal :: Journal
  , wg :: Wg
  , store :: Store
  , random :: Random
  , hubBase :: Maybe T.Text
  , current :: Maybe Verified
  , kem :: Decapsulation
  }

trustOf :: Coordinator -> Trust
trustOf config =
  Trust
    { policy =
        Policy
          { pool = Pool{first = address config.pool.first, last = address config.pool.last}
          , reservedKeys = Set.fromList (config.hub.publicKey : config.edge.publicKey : fmap (.publicKey) config.machines)
          , reservedAddresses = Set.fromList (config.hub.address : config.edge.address : fmap (.address) config.machines)
          , minVersion = sum config.minRosterVersion
          , pinnedDigest = digestOf config.rosterDigest
          }
    , genesis = mapMaybe lockKeyOf config.lockKeys
    }
 where
  address = fromMaybe (Address 0) . parseAddress

newEdge :: Coordinator -> Capabilities -> IO Edge
newEdge config Capabilities{..} = do
  invitations <- newTVarIO mempty
  sighting <- newTVarIO Nothing
  generation <- newTVarIO 0
  endpoints <- newTVarIO Map.empty
  neighbourhood <- newTVarIO 0
  rotations <- newTVarIO Map.empty
  confirmed <- newTVarIO Map.empty
  roster <- newTVarIO current
  offers <- newTVarIO Map.empty
  proposal <- newTVarIO Nothing
  offeredNetworks <- newTVarIO []
  directory <- newTVarIO Nothing
  attempts <- newTVarIO Map.empty
  streams <- newTVarIO noStreams
  sampler <- newSampler
  writing <- newMVar ()
  let trust = trustOf config
  pure Edge{..}

reconcileEdge :: Edge -> IO ()
reconcileEdge = void . reconciled

reconciled :: Edge -> IO Bool
reconciled edge = withMVar edge.writing \_ -> do
  everyone <- edge.store.everyone
  edge.wg.peers edge.config.interface >>= \case
    Left failure -> False <$ edge.journal.write (describeWgError failure)
    Right actual -> do
      let fixed = Set.fromList (edge.config.hub.publicKey : fmap (.publicKey) edge.config.machines)
          wanted = [Wanted{publicKey = stored.publicKey, address = stored.address, presharedKey = stored.edgeKey} | stored <- everyone, Set.notMember stored.publicKey edge.trust.policy.reservedKeys]
          steps = plan fixed wanted actual
      for_ steps.set (edge.wg.setPeer edge.config.interface >=> either (edge.journal.write . describeWgError) pure)
      for_ steps.remove (edge.wg.removePeer edge.config.interface >=> either (edge.journal.write . describeWgError) pure)
      pure (not (null steps.set && null steps.remove))

watchSightings :: Edge -> Listener -> IO ()
watchSightings edge listener = forever do
  _ <- atomically (heard listener)
  peers <- readTVarIO edge.sampler.latest
  now <- edge.clock.now
  changed <- atomically do
    previous <- readTVar edge.sighting
    let next = observe now (hubEndpoint edge.config.hub.publicKey peers) previous
    writeTVar edge.sighting next
    let fixed = edge.config.hub.publicKey : fmap (.publicKey) edge.config.machines
        seen = Map.fromList [(state.publicKey, endpoint) | state <- peers, state.publicKey `notElem` fixed, Just endpoint <- [state.endpoint]]
    known <- readTVar edge.endpoints
    when (seen /= known) do
      writeTVar edge.endpoints seen
      modifyTVar' edge.neighbourhood (+ 1)
    pure (if next /= previous then next else Nothing)
  for_ changed \_ -> edge.journal.write "the hub moved"

keepHealing :: Edge -> Listener -> IO ()
keepHealing edge listener = forever do
  transitions <- atomically (heard listener)
  withMVar edge.writing \_ -> do
    everyone <- edge.store.everyone
    keys <- edge.wg.presharedKeys edge.config.interface
    for_ everyone \stored -> when (stored.edgeKey /= stored.edgeBase) do
      let current = either (const Nothing) (Map.lookup stored.publicKey) keys
          about = filter (concerning stored.publicKey) transitions
      when (Silent stored.publicKey `elem` about && current /= Just stored.edgeBase) do
        settle edge stored stored.edgeBase
        edge.journal.write ("the link to " <> stored.address <> " went silent; the edge offers its base key")
      when (any handshook about && current == Just stored.edgeBase) do
        edge.store.rekeyEdge stored.publicKey stored.edgeBase
        edge.journal.write ("the link to " <> stored.address <> " healed on its base key")
 where
  handshook = \case
    Handshook _ _ -> True
    _ -> False

keepReconciled :: Edge -> IO ()
keepReconciled edge = forever do
  -- The one backstop for lost events: every ten minutes, put WireGuard back to what the store says, and give a
  -- member silent for that long the other of its two keys. It says so whenever it finds anything to do.
  threadDelay (fromIntegral backstopAfter * 1_000_000)
  fixed <- reconciled edge
  when fixed (edge.journal.write "the backstop found the edge's peers out of step with its store and fixed them")
  withMVar edge.writing \_ -> do
    now <- edge.clock.now
    everyone <- edge.store.everyone
    keys <- edge.wg.presharedKeys edge.config.interface
    states <- readTVarIO edge.sampler.latest
    for_ everyone \stored -> for_ (find (\state -> state.publicKey == stored.publicKey) states) \state -> do
      let current = either (const Nothing) (Map.lookup stored.publicKey) keys
          silentSince = if state.latestHandshake == 0 then stored.joined else state.latestHandshake
          other = if current == Just stored.edgeBase then stored.edgeKey else stored.edgeBase
      when (stored.edgeKey /= stored.edgeBase && now - silentSince >= backstopAfter) do
        settle edge stored other
        edge.journal.write ("the backstop found the link to " <> stored.address <> " silent for ten minutes; trying its other key")

backstopAfter :: Integer
backstopAfter = 600

settle :: Edge -> Stored -> T.Text -> IO ()
settle edge stored key = edge.wg.setKey edge.config.interface stored.publicKey key >>= either (edge.journal.write . describeWgError) pure
