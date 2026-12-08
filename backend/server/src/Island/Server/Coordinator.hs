module Island.Server.Coordinator
  ( island
  , enrolment
  ) where

import Control.Concurrent.STM
import Control.Exception (finally)
import Control.Monad.Extra (unless, when, whenMaybe)
import Data.Foldable (find, fold, traverse_)
import Data.Map.Strict qualified as Map
import Data.ProtoLens (Message, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Authority (Caller (..), Need (..))
import Island.Core.Invite (Invitation (..), open, pinIsFree, sweep)
import Island.Core.Streams (departed, entered, isCurrent, nothingSent, sending)
import Island.Server.Caller (addressOf, invitationAddress, isLimited, logged, loggedStream, partnersOf, replacedFor, require, standingOf)
import Island.Server.Config (Coordinator (..), Machine (..))
import Island.Server.Edge (Edge (..))
import Island.Server.Enrol (enrolWith, rejoinWith)
import Island.Server.Env (Clock (..), Journal (..))
import Island.Server.IslandService (EnrolmentServer (..), IslandServer (..))
import Island.Server.Lockdown (dismissWith, historyWith, keepWith, membersWith, offerLockKeyWith, revokeWith, signWith)
import Island.Server.Messages (hubMessage, neighboursMessage, peersMessage)
import Island.Server.Random (Random (..))
import Island.Server.Relay (answerWith, offersFor, pairWith)
import Island.Server.Roster (Verified (..), approvedKeys, lockdown)
import Island.Server.Rotation (confirmWith, rotateWith)
import Island.Server.Served (inviteText, networkWith, offerNetworkWith)
import Island.Server.Store (Store (..), Stored (..))
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

-- Stream liveness: a long stream speaks every 25 s with or without news, the only sign a peer is gone.
heartbeat :: Int
heartbeat = 25_000_000

island :: Edge -> IslandServer
island edge =
  IslandServer
    { watchHub = loggedStream edge "WatchHub" (watchHubWith edge)
    , watchPeers = loggedStream edge "WatchPeers" (watchPeersWith edge)
    , invite = logged edge "Invite" (inviteWith edge)
    , members = logged edge "Members" (membersWith edge)
    , revoke = logged edge "Revoke" (revokeWith edge)
    , watchMembers = loggedStream edge "WatchMembers" (watchMembersWith edge)
    , rotate = logged edge "Rotate" (rotateWith edge)
    , confirm = logged edge "Confirm" (confirmWith edge)
    , sign = logged edge "Sign" (signWith edge)
    , dismiss = logged edge "Dismiss" (dismissWith edge)
    , offerLockKey = logged edge "OfferLockKey" (offerLockKeyWith edge)
    , pair = logged edge "Pair" (pairWith edge)
    , answer = logged edge "Answer" (answerWith edge)
    , publish = logged edge "Publish" (publishWith edge)
    , offerNetwork = logged edge "OfferNetwork" (offerNetworkWith edge)
    , history = logged edge "History" (historyWith edge)
    , keep = logged edge "Keep" (keepWith edge)
    }

enrolment :: Edge -> EnrolmentServer
enrolment edge = EnrolmentServer{enrol = enrolWith edge, network = networkWith edge, rejoin = rejoinWith edge}

watchHubWith :: Edge -> Rpc.Context -> Wire.WatchHubRequest -> (Wire.WatchHubResponse -> IO ()) -> IO ()
watchHubWith edge context _ send = do
  require edge ApprovedOnly context
  following edge ("hub " <> fold (addressOf context)) (readTVar edge.sighting) (pure . fmap hubMessage) send

following :: (Eq a, Message message) => Edge -> T.Text -> STM a -> (a -> IO (Maybe message)) -> (message -> IO ()) -> IO ()
following edge key observed compose send = do
  ticket <- atomically (stateTVar edge.streams (entered key))
  let current = isCurrent key ticket <$> readTVar edge.streams
      offer due seen sent =
        compose seen >>= \case
          Nothing -> pure (sent, False)
          Just message -> maybe (pure (sent, False)) (\next -> (next, True) <$ send message) (sending due (encodeMessage message) sent)
      renewed due wasSent timer = if due || wasSent then registerDelay heartbeat else pure timer
      loop previous sent timer =
        waitFor current observed previous timer >>= traverse_ \(seen, due) -> do
          (next, wasSent) <- offer due seen sent
          renewed due wasSent timer >>= loop seen next
      begin = do
        seen <- atomically observed
        (sent, _) <- offer True seen nothingSent
        registerDelay heartbeat >>= loop seen sent
  begin `finally` atomically (modifyTVar' edge.streams (departed key ticket))

waitFor :: (Eq a) => STM Bool -> STM a -> a -> TVar Bool -> IO (Maybe (a, Bool))
waitFor live observed previous timer =
  atomically do
    still <- live
    if not still
      then pure Nothing
      else do
        current <- observed
        expired <- readTVar timer
        unless (current /= previous || expired) retry
        pure (Just (current, expired))

admittedOf :: Edge -> Maybe Verified -> [Stored] -> [Stored]
admittedOf edge current everyone
  | lockdown edge.trust = filter (\stored -> Set.member stored.publicKey (approvedKeys current)) everyone
  | otherwise = everyone

watchPeersWith :: Edge -> Rpc.Context -> Wire.WatchPeersRequest -> (Wire.WatchPeersResponse -> IO ()) -> IO ()
watchPeersWith edge context _ send = do
  require edge HubOnly context
  let observed = (,,) <$> readTVar edge.generation <*> (Map.keys <$> readTVar edge.offers) <*> readTVar edge.sighting
      tell _ = do
        everyone <- edge.store.everyone
        current <- readTVarIO edge.roster
        offers <- atomically (offersFor edge edge.config.hub.publicKey)
        earliest <- edge.store.earliestRoster
        sighting <- readTVarIO edge.sighting
        pure (Just (peersMessage (admittedOf edge current everyone) & #maybe'roster .~ fmap (.signed) current & #offers .~ offers & #earliest .~ sum earliest & #maybe'hub .~ fmap hubMessage sighting))
  following edge "peers" observed tell send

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
  fixed <- invitationAddress edge context now (request ^. #address) (request ^. #slot)
  code <- edge.random.code
  open' <- Map.size . sweep now <$> readTVarIO edge.invitations
  when (open' >= 16) (Rpc.throwRpc Rpc.ResourceExhausted "too many invitations are open")
  let choose = do
        pin <- edge.random.pin
        taken <- readTVarIO edge.invitations
        if pinIsFree pin (sweep now taken) then pure pin else choose
  pin <- whenMaybe (request ^. #pin) choose
  invitation <- atomically do
    (invitation, invitations) <- open now code pin fixed . replacedFor (request ^. #slot) fixed . sweep now <$> readTVar edge.invitations
    writeTVar edge.invitations invitations
    pure invitation
  edge.journal.write "invitation opened"
  text <- inviteText edge context invitation.code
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
      tell _ = do
        caller <- standingOf edge context
        stored <- edge.store.everyone
        current <- readTVarIO edge.roster
        seen <- readTVarIO edge.endpoints
        offers <- atomically (offersFor edge me.publicKey)
        let others = if caller == Approved && not (isLimited edge me.address) then partnersOf edge stored me.publicKey (admittedOf edge current stored) else []
        published <- readTVarIO edge.directory
        pure (Just (neighboursMessage me.publicKey (if caller == Approved then others else []) seen & #maybe'roster .~ (if caller == Approved then fmap (.signed) current else Nothing) & #offers .~ offers & #maybe'directory .~ (if caller == Approved then published else Nothing)))
  following edge ("members " <> me.publicKey) observed tell send
