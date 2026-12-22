module Island.Server.Exits
  ( carriedExit
  , checkExits
  , forwarding
  , keepForwarding
  , carryExit
  ) where

import Control.Applicative ((<|>))
import Control.Exception (throwIO)
import Control.Monad (when)
import Data.Bits ((.|.))
import Data.Foldable (find, fold, for_)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe)
import Data.Text qualified as T
import Data.Word (Word32)
import Island.Core.Address (Pool (..), parseAddress)
import Island.Core.Candidate (islandWith)
import Island.Core.Exit (Forwarding (..), forwardingBatch, internetBut)
import Island.Core.Netlink (NetlinkError (..), ackFlag, createFlag, exclusiveFlags, replaceFlag)
import Island.Core.Route (Rule (..), deleteRouteKind, deleteRuleKind, routeKind, rule, ruleKind, tableRoute)
import Island.Core.WireGuard (Allowed, DeviceReport (..), PeerReport (..), PeerUpdate (..), deviceUpdate, peerUpdate)
import Island.Server.Config (Agent (..), Exit (..), Machine (..), Range (..))
import Island.Server.Env (Journal (..))
import Island.Server.Kernel (deviceOf, encodeKey, updateDevice)
import Island.Server.Netlink (exchange, netfilterFamily, routeFamily, transact, withChannel)
import Network.Socket (ifNameToIndex)

{- | The one exit the hub at this address forwards to, since WireGuard gives a prefix to one peer of an interface: its own
when it offers one, otherwise the first machine in the operator's list.
-}
carriedExit :: T.Text -> [Exit] -> Maybe Exit
carriedExit hub exits = find (\exit -> exit.address == hub) exits <|> listToMaybe exits

-- | Only the hub and the machines it declares can be exits, by these addresses, and never the edge.
checkExits :: [T.Text] -> T.Text -> [Exit] -> Either T.Text ()
checkExits declared edge exits = for_ exits \exit -> do
  when (exit.address == edge || exit.address `notElem` declared) (Left ("the exit " <> exit.name <> " at " <> exit.address <> " is neither the hub nor a machine it declares"))
  when (any (isNothing . parseAddress) exit.resolver) (Left ("the resolver of the exit " <> exit.name <> " is not an IPv4 address"))

{- | What this host forwards as an exit: its interface, an island address with the prefix, the members' pool, the limited
members refused, and the resolver it opens.
-}
forwarding :: T.Text -> (T.Text, Int) -> Range -> [T.Text] -> Maybe T.Text -> Bool -> Either T.Text Forwarding
forwarding interface (address, prefix) pool refused resolver masquerades = do
  first <- parsed pool.first
  last' <- parsed pool.last
  denied <- traverse parsed refused
  opened <- traverse parsed resolver
  pure Forwarding{interface, island = islandWith address prefix, members = Pool{first, last = last'}, refused = denied, resolver = opened, masquerades}
 where
  parsed text = maybe (Left (text <> " is not an IPv4 address")) Right (parseAddress text)

-- | Installs what the host forwards as an exit, or removes what an earlier run installed.
keepForwarding :: Journal -> Maybe Forwarding -> IO ()
keepForwarding journal host =
  withChannel netfilterFamily (`transact` forwardingBatch 1 host) >>= \case
    Left failure | isJust host -> throwIO (userError ("the exit's firewall table was refused: " <> show failure))
    _ -> for_ host \standing -> journal.write (if standing.masquerades then "an exit: members' internet traffic leaves here" else "members' internet traffic goes to the exit through here")

{- | Sends members' internet traffic to the machine the hub carries as an exit: its peer is allowed every address but the
island's, and whatever arrives on the island and only the hub's default route would match goes back out to it. The hub's
own traffic keeps the hub's routes. With no such machine, what an earlier run set is taken back.
-}
carryExit :: Journal -> Agent -> IO ()
carryExit journal config = do
  settled "the exit's routes" (carryInternet config.interface (internetBut [islandWith config.hubAddress (fromMaybe 24 config.prefix)]) (fmap (.publicKey) machine))
  index <- fmap fromIntegral <$> ifNameToIndex (T.unpack config.interface)
  for_ index \at ->
    if isJust machine
      then do
        settled "the exit's route" (routed routeKind (ackFlag .|. createFlag .|. replaceFlag) (tableRoute exitTable at))
        for_ rules (tolerating 17 "the exit's rule" . routed ruleKind (ackFlag .|. createFlag .|. exclusiveFlags) . rule)
      else do
        for_ rules (tolerating 2 "the exit's rule" . routed deleteRuleKind ackFlag . rule)
        tolerating 3 "the exit's route" (routed deleteRouteKind ackFlag (tableRoute exitTable at))
 where
  machine = carriedExit config.hubAddress (fromMaybe [] config.exits) >>= \exit -> find (\declared -> declared.address == exit.address && exit.address /= config.hubAddress) config.machines
  -- What the hub routes itself stays its own: only its default route gives way to the exit.
  rules =
    [ Rule{priority = exitTable, arriving = config.interface, from = 254, suppressed = Just 0}
    , Rule{priority = exitTable + 1, arriving = config.interface, from = exitTable, suppressed = Nothing}
    ]
  routed kind flags payload = withChannel routeFamily \channel -> exchange channel kind flags payload
  settled what action = action >>= either (\failure -> journal.write (what <> " was refused: " <> T.pack (show failure))) (const (pure ()))
  -- An errno that says it is already so.
  tolerating errno what action =
    action >>= \case
      Left (Refused refused) | refused == errno -> pure ()
      outcome -> settled what (pure outcome)

-- | Allows these prefixes to one peer, or to none, and takes them from every other; what else each is allowed stays.
carryInternet :: T.Text -> [Allowed] -> Maybe T.Text -> IO (Either NetlinkError ())
carryInternet interface internet carrier =
  deviceOf interface >>= \case
    Left failure -> pure (Left failure)
    Right device -> case foldMap changed device.peers of
      [] -> pure (Right ())
      peers -> updateDevice (deviceUpdate interface peers)
 where
  changed peer =
    let wanted = filter (`notElem` internet) peer.allowed <> fold [internet | Just (encodeKey peer.publicKey) == carrier]
     in [(peerUpdate peer.publicKey){allowed = Just wanted} | any (`notElem` wanted) peer.allowed || any (`notElem` peer.allowed) wanted]

-- | The routing table and rule priority island keeps for its exit.
exitTable :: Word32
exitTable = 7410
