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
import Data.Foldable (find, for_)
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe)
import Data.Text qualified as T
import Data.Word (Word32)
import Island.Core.Address (Pool (..), parseAddress)
import Island.Core.Candidate (islandWith)
import Island.Core.Exit (Forwarding (..), everywhere, forwardingBatch, internetBut)
import Island.Core.Route (Rule (..))
import Island.Server.Config (Agent (..), Exit (..), Machine (..), Range (..))
import Island.Server.Env (Journal (..))
import Island.Server.Kernel (carryInternet, defaultRoute, keepRules)
import Island.Server.Netlink (netfilterFamily, transact, withChannel)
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
members refused, the resolver it opens, whether the traffic leaves here and whether this is a machine rather than the hub.
-}
forwarding :: T.Text -> (T.Text, Int) -> Range -> [T.Text] -> Maybe T.Text -> Bool -> Bool -> Either T.Text Forwarding
forwarding interface (address, prefix) pool refused resolver masquerades sheltered = do
  first <- parsed pool.first
  last' <- parsed pool.last
  denied <- traverse parsed refused
  opened <- traverse parsed resolver
  pure Forwarding{interface, island = islandWith address prefix, members = Pool{first, last = last'}, refused = denied, resolver = opened, masquerades, sheltered}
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
  settled (carryInternet config.interface (`elem` internet) internet (fmap (.publicKey) machine))
  when (isJust machine) do
    index <- ifNameToIndex (T.unpack config.interface)
    for_ index (settled . defaultRoute hubTable . fromIntegral)
  settled (void <$> keepRules hubTable (if isJust machine then rules else []))
 where
  internet = internetBut [islandWith config.hubAddress (fromMaybe 24 config.prefix)]
  machine = carriedExit config.hubAddress (fromMaybe [] config.exits) >>= \exit -> find (\declared -> declared.address == exit.address && exit.address /= config.hubAddress) config.machines
  -- What the hub routes itself stays its own: only its default route gives way to the exit.
  rules =
    [ Rule{priority = hubTable, bound = everywhere, arriving = Just config.interface, unmarked = Nothing, from = Just 254, suppressed = Just 0}
    , Rule{priority = hubTable + 1, bound = everywhere, arriving = Just config.interface, unmarked = Nothing, from = Just hubTable, suppressed = Nothing}
    , -- With the interface gone the table is empty: members' traffic then goes nowhere, never out of the hub.
      Rule{priority = hubTable + 2, bound = everywhere, arriving = Just config.interface, unmarked = Nothing, from = Nothing, suppressed = Nothing}
    ]
  settled action = action >>= either (\failure -> journal.write ("the way to the exit was refused: " <> T.pack (show failure))) pure

-- | The routing table for members' internet traffic on the hub, and the first of its rules' priorities.
hubTable :: Word32
hubTable = 7400
