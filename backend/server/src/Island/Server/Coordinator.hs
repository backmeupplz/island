{-# LANGUAGE TemplateHaskell #-}

module Island.Server.Coordinator
  ( Edge (..)
  , Capabilities (..)
  , IslandServer (..)
  , IslandClient (..)
  , EnrolmentServer (..)
  , EnrolmentClient (..)
  , newEdge
  , island
  , enrolment
  , watchSightings
  , reconcileEdge
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.STM
import Control.Monad.Extra (forever, unless, when, whenMaybe)
import Data.Foldable (find, fold, for_, traverse_)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Island.Core.Authority (Caller (..), Need (..))
import Island.Core.Dump (PeerState (..))
import Island.Core.Hub (hubEndpoint, observe)
import Island.Core.Invite (Invitation (..), open, pinIsFree, sweep)
import Island.Server.Caller (addressOf, callerOf, require, standingOf)
import Island.Server.Config (Coordinator (..), Machine (..))
import Island.Server.Edge (Capabilities (..), Edge (..), newEdge, reconcileEdge)
import Island.Server.Enrol (enrolWith, networkWith, servedNetwork)
import Island.Server.Env (Clock (..), Journal (..))
import Island.Server.Lockdown (dismissWith, membersWith, offerLockKeyWith, revokeWith, signWith)
import Island.Server.Messages (hubMessage, neighboursMessage, peersMessage)
import Island.Server.Network (Invite (..), Network (..), NetworkError (..), networkDigest, renderInvite)
import Island.Server.Random (Random (..))
import Island.Server.Relay (answerWith, offersFor, pairWith)
import Island.Server.Roster (Verified (..), approvedKeys, lockdown)
import Island.Server.Rotation (confirmWith, rotateWith)
import Island.Server.Store (Store (..), Stored (..))
import Island.Server.Wg (Wg (..), describeWgError)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

Rpc.deriveService ''Wire.Island
Rpc.deriveService ''Wire.Enrolment

heartbeat :: Int
heartbeat = 25_000_000

island :: Edge -> IslandServer
island edge =
  IslandServer
    { watchHub = watchHubWith edge
    , watchPeers = watchPeersWith edge
    , invite = inviteWith edge
    , members = membersWith edge
    , revoke = revokeWith edge
    , watchMembers = watchMembersWith edge
    , rotate = rotateWith edge
    , confirm = confirmWith edge
    , sign = signWith edge
    , dismiss = dismissWith edge
    , offerLockKey = offerLockKeyWith edge
    , pair = pairWith edge
    , answer = answerWith edge
    , publish = publishWith edge
    }

enrolment :: Edge -> EnrolmentServer
enrolment edge = EnrolmentServer{enrol = enrolWith edge, network = networkWith edge}

watchHubWith :: Edge -> Rpc.Context -> Wire.WatchHubRequest -> (Wire.WatchHubResponse -> IO ()) -> IO ()
watchHubWith edge context _ send = do
  require edge ApprovedOnly context
  let loop previous = do
        current <- waitFor (readTVar edge.sighting) previous
        traverse_ (send . hubMessage) current
        loop current
  current <- readTVarIO edge.sighting
  traverse_ (send . hubMessage) current
  loop current

waitFor :: (Eq a) => STM a -> a -> IO a
waitFor observed previous = do
  timer <- registerDelay heartbeat
  atomically do
    current <- observed
    expired <- readTVar timer
    unless (current /= previous || expired) retry
    pure current

admittedOf :: Edge -> Maybe Verified -> [Stored] -> [Stored]
admittedOf edge current everyone
  | lockdown edge.trust = filter (\stored -> Set.member stored.publicKey (approvedKeys current)) everyone
  | otherwise = everyone

watchPeersWith :: Edge -> Rpc.Context -> Wire.WatchPeersRequest -> (Wire.WatchPeersResponse -> IO ()) -> IO ()
watchPeersWith edge context _ send = do
  require edge HubOnly context
  let observed = (,) <$> readTVar edge.generation <*> (Map.keys <$> readTVar edge.offers)
      tell = do
        everyone <- edge.store.everyone
        current <- readTVarIO edge.roster
        offers <- atomically (offersFor edge edge.config.hub.publicKey)
        send (peersMessage (admittedOf edge current everyone) & #maybe'roster .~ fmap (.signed) current & #offers .~ offers)
      loop previous = do
        next <- waitFor observed previous
        tell
        loop next
  tell
  atomically observed >>= loop

publishWith :: Edge -> Rpc.Context -> Wire.PublishRequest -> IO Wire.PublishResponse
publishWith edge context request = do
  require edge HubOnly context
  atomically do
    writeTVar edge.directory (Just (request ^. #directory))
    modifyTVar' edge.neighbourhood (+ 1)
  pure defMessage

inviteWith :: Edge -> Rpc.Context -> Wire.InviteRequest -> IO Wire.InviteResponse
inviteWith edge context request = do
  require edge ApprovedOnly context
  now <- edge.clock.now
  code <- edge.random.code
  open' <- Map.size . sweep now <$> readTVarIO edge.invitations
  when (open' >= 16) (Rpc.throwRpc Rpc.ResourceExhausted "too many invitations are open")
  let choose = do
        pin <- edge.random.pin
        taken <- readTVarIO edge.invitations
        if pinIsFree pin (sweep now taken) then pure pin else choose
  pin <- whenMaybe (request ^. #pin) choose
  invitation <- atomically do
    (invitation, invitations) <- open now code pin . sweep now <$> readTVar edge.invitations
    writeTVar edge.invitations invitations
    pure invitation
  edge.journal.write "invitation opened"
  caller <- callerOf edge context
  served <- if caller == Local then servedNetwork edge else pure (Left NotAnInvite)
  let text = either (const "") (\(network, bytes) -> renderInvite Invite{code = invitation.code, host = network.host, port = network.port, digest = networkDigest bytes}) served
  pure
    ( defMessage
        & #code .~ invitation.code
        & #pin .~ fold invitation.pin
        & #expiresUnix .~ fromIntegral invitation.expires
        & #text .~ text
    )

watchMembersWith :: Edge -> Rpc.Context -> Wire.WatchMembersRequest -> (Wire.WatchMembersResponse -> IO ()) -> IO ()
watchMembersWith edge context _ send = do
  require edge AnyEnrolled context
  everyone <- edge.store.everyone
  me <- maybe (Rpc.throwRpc Rpc.PermissionDenied "direct traffic is between enrolled devices") pure (find (\stored -> Just stored.address == addressOf context) everyone)
  let observed = (,) <$> readTVar edge.neighbourhood <*> (Map.keys <$> readTVar edge.offers)
      tell = do
        caller <- standingOf edge context
        stored <- edge.store.everyone
        current <- readTVarIO edge.roster
        seen <- readTVarIO edge.endpoints
        offers <- atomically (offersFor edge me.publicKey)
        let others = if caller == Approved then admittedOf edge current stored else []
        published <- readTVarIO edge.directory
        send (neighboursMessage me.publicKey (if caller == Approved then others else []) seen & #maybe'roster .~ (if caller == Approved then fmap (.signed) current else Nothing) & #offers .~ offers & #maybe'directory .~ (if caller == Approved then published else Nothing))
      loop previous = do
        next <- waitFor observed previous
        tell
        loop next
  tell
  atomically observed >>= loop

watchSightings :: Edge -> IO ()
watchSightings edge = forever do
  edge.wg.peers edge.config.interface >>= \case
    Left failure -> edge.journal.write (describeWgError failure)
    Right peers -> do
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
  threadDelay 2_000_000
