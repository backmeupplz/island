module Island.Server.Exits
  ( carriedExit
  , checkExits
  , forwarding
  , keepForwarding
  , carryExit
  ) where

import Control.Applicative ((<|>))
import Control.Exception (throwIO)
import Control.Monad (void, when)
import Data.Bits ((.|.))
import Data.Foldable (find, fold, for_)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe)
import Data.Text qualified as T
import Data.Word (Word32)
import Island.Core.Address (Pool (..), parseAddress)
import Island.Core.Candidate (islandWith)
import Island.Core.Exit (Forwarding (..), everywhere, forwardingBatch, internetBut)
import Island.Core.Netlink (Message (..), NetlinkError, ackFlag, createFlag, dumpFlags, exclusiveFlags, replaceFlag)
import Island.Core.Route (Rule (..), decodeRule, deleteRuleKind, dumpRequest, dumpRuleKind, routeKind, rule, ruleKind, tableRoute)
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
  settled (carryInternet config.interface (internetBut [islandWith config.hubAddress (fromMaybe 24 config.prefix)]) (fmap (.publicKey) machine))
  when (isJust machine) do
    index <- ifNameToIndex (T.unpack config.interface)
    for_ index (settled . defaultRoute hubTable . fromIntegral)
  settled (keepRules hubTable (if isJust machine then rules else []))
 where
  machine = carriedExit config.hubAddress (fromMaybe [] config.exits) >>= \exit -> find (\declared -> declared.address == exit.address && exit.address /= config.hubAddress) config.machines
  -- What the hub routes itself stays its own: only its default route gives way to the exit.
  rules =
    [ Rule{priority = hubTable, bound = everywhere, arriving = Just config.interface, from = 254, suppressed = Just 0}
    , Rule{priority = hubTable + 1, bound = everywhere, arriving = Just config.interface, from = hubTable, suppressed = Nothing}
    ]
  settled action = action >>= either (\failure -> journal.write ("the way to the exit was refused: " <> T.pack (show failure))) pure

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

-- | Leaves these rules, and no others, among the ten priorities from this one on; those in place are never lifted.
keepRules :: Word32 -> [Rule] -> IO (Either NetlinkError ())
keepRules first wanted = withChannel routeFamily \channel ->
  exchange channel dumpRuleKind dumpFlags dumpRequest >>= \case
    Left failure -> pure (Left failure)
    Right listed -> do
      let held = [each | message <- listed, Just each <- [decodeRule message.payload], each.priority >= first, each.priority < first + 10]
      sequence_
        <$> traverse
          (\(kind, flags, each) -> void <$> exchange channel kind (ackFlag .|. flags) (rule each))
          ([(ruleKind, exclusiveFlags, each) | each <- wanted, each `notElem` held] <> [(deleteRuleKind, 0, each) | each <- held, each `notElem` wanted])

-- | The table's one route: everything out of this interface.
defaultRoute :: Word32 -> Word32 -> IO (Either NetlinkError ())
defaultRoute table index = withChannel routeFamily \channel -> void <$> exchange channel routeKind (ackFlag .|. createFlag .|. replaceFlag) (tableRoute table index)

-- | The routing table for members' internet traffic on the hub, and the first of its rules' priorities.
hubTable :: Word32
hubTable = 7400
