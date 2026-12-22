module Island.Server.Exits
  ( forwarding
  , keepForwarding
  , carryExit
  , keepCarrying
  ) where

import Control.Monad (mfilter, void, when)
import Data.Either.Extra (mapLeft)
import Data.Foldable (find, fold, for_, traverse_)
import Data.List.Extra (zipWithFrom)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, mapMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word32)
import Island.Core.Address (Pool (..), parseAddress)
import Island.Core.Candidate (islandWith, within)
import Island.Core.Exit (Forwarding (..), everywhere, forwardingBatch, internetBut)
import Island.Core.Route (Rule (..))
import Island.Core.WireGuard (Allowed (..))
import Island.Server.Config (Agent (..), Exit (..), Machine (..), Range (..), carriedExit)
import Island.Server.Env (Journal (..))
import Island.Server.Kernel (carryInternet, defaultRoute, keepRules)
import Island.Server.Netlink (netfilterFamily, transact, withChannel)
import Island.Server.NetworkEvents (onNetworkEvents)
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

{- | Sends members' internet traffic to the exit the hub carries. A machine's peer is allowed every address but the
island's, and whatever arrives on the island and only the hub's default route would match goes back out to it. The hub's
own traffic keeps the hub's routes. Without a machine to carry, what an earlier run set is taken back. The firewall comes
first, and without it nothing is carried.
-}
carryExit :: Journal -> Agent -> IO ()
carryExit journal config =
  either (pure . Left) keepForwarding (traverse (\exit -> offered <$> forwarding config.interface island config.pool exit.resolver) carried) >>= \case
    Left problem -> journal.write ("the hub carries no exit: " <> problem)
    Right () -> do
      settled (carryInternet config.interface (`elem` internet) internet ((.publicKey) <$> machine))
      when (isJust machine) (ifNameToIndex (T.unpack config.interface) >>= traverse_ (settled . defaultRoute hubTable . fromIntegral))
      settled (void <$> keepRules hubTable (if isJust machine then rules else []))
 where
  island = (config.hubAddress, fromMaybe 24 config.prefix)
  subnet = uncurry islandWith island
  internet = internetBut [subnet]
  carried = carriedExit config.hubAddress (fold config.exits)
  own = isJust carried && null machine
  machine = mfilter ((/= config.hubAddress) . (.address)) carried >>= \exit -> find ((== exit.address) . (.address)) config.machines
  offered host = host{refused = mapMaybe parseAddress (Map.elems (Map.withoutKeys (fold config.limited) (Set.fromList (fold (carried >>= (.limited)))))), masquerades = own, sheltered = False}
  resolver = filter (not . within subnet . (.address)) [islandWith text 32 | text <- foldMap (foldMap pure . (.resolver)) carried]
  -- What the hub routes itself stays its own, but for the exit's resolver: only its default route gives way to the exit.
  rules =
    zipWithFrom
      (\priority each -> each{priority})
      hubTable
      ( [toExit{bound} | bound <- resolver]
          <> [ toExit{from = Just 254, suppressed = Just 0}
             , toExit
             , -- With the interface gone the table is empty: members' traffic then goes nowhere, never out of the hub.
               toExit{from = Nothing}
             ]
      )
  toExit = Rule{priority = hubTable, bound = everywhere, arriving = Just config.interface, unmarked = Nothing, from = Just hubTable, suppressed = Nothing}
  settled action = action >>= either (\failure -> journal.write ("the way to the exit was refused: " <> T.pack (show failure))) pure

{- | Carries the exit from the start, and again when the host's network changes: an interface set up again has neither the
exit's prefixes nor its route.
-}
keepCarrying :: Journal -> Agent -> IO ()
keepCarrying journal config = do
  carryExit journal config
  for_ (carriedExit config.hubAddress (fold config.exits)) \exit -> journal.write ("members' internet traffic goes to the exit " <> exit.name)
  onNetworkEvents journal (carryExit journal config)

-- | The routing table for members' internet traffic on the hub, and the first of its rules' priorities.
hubTable :: Word32
hubTable = 7400
