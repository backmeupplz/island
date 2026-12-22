module Island.Server.Exits
  ( forwarding
  , keepForwarding
  , keepOffering
  , carryExit
  , keepCarrying
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (mapConcurrently_)
import Control.Monad (forever, mfilter, void, when)
import Data.Either.Extra (mapLeft)
import Data.Foldable (find, fold)
import Data.List.Extra (zipWithFrom)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, mapMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word32)
import Island.Core.Address (Pool (..), parseAddress)
import Island.Core.Candidate (islandWith, within)
import Island.Core.Exit (Forwarding (..), everywhere, forwardingBatch, forwardingTable, internetBut, sharedRanges)
import Island.Core.Nftables (ipv4)
import Island.Core.Route (Rule (..))
import Island.Core.WireGuard (Allowed (..))
import Island.Server.Config (Agent (..), Exit (..), Machine (..), Range (..), carriedExit)
import Island.Server.Env (Journal (..))
import Island.Server.Kernel (carryInternet, defaultRoute, keepRules)
import Island.Server.Netlink (netfilterFamily, transact, withChannel)
import Island.Server.NetworkEvents (onNetworkEvents, onRuleEvents, onTableGone)
import Network.Socket (ifNameToIndex)

{- | What a machine forwards as an exit: its interface, an island address with the prefix, the members' pool and the
resolver it opens.
-}
forwarding :: T.Text -> (T.Text, Int) -> Range -> Maybe T.Text -> Either T.Text Forwarding
forwarding interface (address, prefix) pool resolver = do
  first <- parsed pool.first
  last' <- parsed pool.last
  opened <- traverse parsed resolver
  pure Forwarding{interface, island = islandWith address prefix, members = Pool{first, last = last'}, refused = [], resolver = opened, masquerades = True, sheltered = True}
 where
  parsed text = maybe (Left (text <> " is not an IPv4 address")) Right (parseAddress text)

-- | Installs what the host forwards as an exit, or removes what an earlier run installed.
keepForwarding :: Maybe Forwarding -> IO (Either T.Text ())
keepForwarding host = do
  outcome <- withChannel netfilterFamily (`transact` forwardingBatch 1 host)
  pure if isJust host then mapLeft (("the exit's firewall table was refused: " <>) . T.pack . show) outcome else Right ()

-- | Installs what a machine forwards as an exit again whenever another program empties the firewall.
keepOffering :: Journal -> Forwarding -> IO ()
keepOffering journal host = onTableGone journal [ipv4] forwardingTable (keepForwarding (Just host) >>= either journal.write pure)

{- | Sends members' internet traffic to the exit the hub carries, and says whether it does. A machine's peer is allowed
the internet, never an address of the island or a private one but the resolver's, and whatever arrives on the island for
the internet goes back out to it. The hub's own traffic keeps the hub's routes. Without a machine to carry, what an
earlier run set is taken back. The firewall comes first, and without it nothing is carried.
-}
carryExit :: Journal -> Agent -> IO Bool
carryExit journal config =
  either (pure . Left) keepForwarding (traverse (\exit -> offered <$> forwarding config.interface island config.pool exit.resolver) carried) >>= \case
    Left problem -> False <$ journal.write ("the hub carries no exit: " <> problem)
    Right () ->
      and
        <$> sequence
          [ settled (carryInternet config.interface kept internet ((.publicKey) <$> machine))
          , if isJust machine then ifNameToIndex (T.unpack config.interface) >>= maybe (pure False) (settled . defaultRoute hubTable . fromIntegral) else pure True
          , settled (void <$> keepRules hubTable (if isJust machine then rules else []))
          ]
 where
  island = (config.hubAddress, fromMaybe 24 config.prefix)
  subnet = uncurry islandWith island
  open = internetBut (subnet : sharedRanges)
  internet = open <> resolver
  -- A peer that carried the internet had a resolver's address with it, perhaps not the one there is now.
  kept allowed = [each | each <- allowed, each `notElem` internet, not (each.prefix == 32 && any (`elem` open) allowed && not (within subnet each.address))]
  carried = carriedExit config.hubAddress (fold config.exits)
  own = isJust carried && null machine
  machine = mfilter ((/= config.hubAddress) . (.address)) carried >>= \exit -> find ((== exit.address) . (.address)) config.machines
  offered host = host{refused = mapMaybe parseAddress (Map.elems (Map.withoutKeys (fold config.limited) (Set.fromList (fold (carried >>= (.limited)))))), masquerades = own, sheltered = False}
  resolver = filter (not . within subnet . (.address)) [islandWith text 32 | text <- foldMap (foldMap pure . (.resolver)) carried]
  -- The island and the hub's private networks, which published ports lead to, keep the hub's routes; the exit's resolver
  -- and the internet do not.
  rules =
    zipWithFrom
      (\priority each -> each{priority})
      hubTable
      ( [toExit{bound} | bound <- resolver]
          <> [toExit{bound, from = Just 254, suppressed = Just 0} | bound <- subnet : sharedRanges]
          <> [ toExit
             , -- With the interface gone the table is empty: members' traffic then goes nowhere, never out of the hub.
               toExit{from = Nothing}
             ]
      )
  toExit = Rule{priority = hubTable, bound = everywhere, arriving = Just config.interface, unmarked = Nothing, service = Nothing, from = Just hubTable, suppressed = Nothing}
  settled action = action >>= either (\failure -> False <$ journal.write ("the way to the exit was refused: " <> T.pack (show failure))) (const (pure True))

{- | Carries the exit from the start, and again when the host's network, its routing rules or its firewall change: an
interface set up again has neither the exit's prefixes nor its route, systemd-networkd drops rules it did not make, and a
reload of nftables can empty the whole ruleset.
-}
keepCarrying :: Journal -> Agent -> IO ()
keepCarrying journal config = do
  carrying <- carryExit journal config
  case carriedExit config.hubAddress (fold config.exits) of
    Nothing -> forever (threadDelay maxBound)
    Just exit -> do
      when carrying (journal.write ("members' internet traffic goes to the exit " <> exit.name))
      let again = void (carryExit journal config)
      mapConcurrently_ id [onNetworkEvents journal again, onRuleEvents journal again, onTableGone journal [ipv4] forwardingTable again]

-- | The routing table for members' internet traffic on the hub, and the first of its rules' priorities.
hubTable :: Word32
hubTable = 7400
