module Island.Server.Tunneld.Interface
  ( ApplyError (..)
  , applyQuick
  , holdInside
  , takeDown
  , handshakesOf
  , describeApplyError
  ) where

import Control.Exception (Exception, throwIO, try)
import Control.Monad (unless, void, when)
import Data.Bits ((.|.))
import Data.ByteString qualified as ByteString
import Data.Foldable (fold, for_, traverse_)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Read qualified as Read
import Data.Word (Word16, Word32)
import Island.Core.Candidate (holds)
import Island.Core.Dump (parseEndpoint)
import Island.Core.EdgeFilter (EdgeRule, filterBatch)
import Island.Core.Netlink (Message (..), NetlinkError (..), ackFlag, createFlag, dumpFlags, exclusiveFlags, replaceFlag)
import Island.Core.Quick (Quick (..), QuickPeer (..))
import Island.Core.Route
import Island.Core.WireGuard (Allowed (..), DeviceReport (..), DeviceUpdate (..), PeerReport (..), PeerUpdate (..), peerUpdate, subnetOf)
import Island.Server.Kernel (decodeKey, deviceOf, encodeKey, keepInside, letOut, parseIp, resolveDestination, updateDevice)
import Island.Server.Netlink (exchange, netfilterFamily, routeFamily, transact, withChannel)
import Network.Socket (ifNameToIndex)

data ApplyError
  = BadKey T.Text
  | BadAddress T.Text
  | BadEndpoint T.Text
  | DefaultRoute T.Text
  | Rejected NetlinkError
  deriving stock (Eq, Show)
  deriving anyclass (Exception)

describeApplyError :: ApplyError -> T.Text
describeApplyError = \case
  BadKey text -> "not a WireGuard key: " <> text
  BadAddress text -> "not an address with a prefix: " <> text
  BadEndpoint text -> "not an endpoint: " <> text
  DefaultRoute text -> "only the exit chosen carries a default route or any address outside the island: " <> text
  Rejected reason -> "the kernel refused: " <> T.pack (show reason)

kernel :: IO (Either NetlinkError a) -> IO a
kernel action = action >>= either (throwIO . Rejected) pure

routed :: Word16 -> Word16 -> ByteString.ByteString -> IO [Message]
routed kind flags payload = kernel (withChannel routeFamily \channel -> exchange channel kind flags payload)

cidr :: T.Text -> IO Allowed
cidr text = case T.splitOn "/" text of
  [address, bits] | Right (prefix, "") <- Read.decimal bits, prefix <= (128 :: Int) -> parseIp address >>= maybe (throwIO (BadAddress text)) (\ip -> pure Allowed{address = ip, prefix = fromIntegral prefix})
  _ -> throwIO (BadAddress text)

key :: T.Text -> IO ByteString.ByteString
key text = either (const (throwIO (BadKey text))) pure (decodeKey text)

peerOf :: (Allowed -> Bool) -> Maybe T.Text -> QuickPeer -> IO PeerUpdate
peerOf inIsland carrier peer = do
  publicKey <- key peer.publicKey
  presharedKey <- maybe (pure (ByteString.replicate 32 0)) key peer.presharedKey
  allowed <- traverse cidr peer.allowedIps
  unless (carrier == Just peer.publicKey || all inIsland allowed) (throwIO (DefaultRoute (T.intercalate ", " peer.allowedIps)))
  endpoint <- traverse (\text -> maybe (throwIO (BadEndpoint text)) (kernel . resolveDestination) (parseEndpoint text)) peer.endpoint
  pure PeerUpdate{publicKey, remove = False, presharedKey = Just presharedKey, endpoint, keepalive = Just (maybe 0 fromIntegral peer.keepalive), allowed = Just allowed}

indexOf :: T.Text -> IO (Maybe Word32)
indexOf interface = fmap fromIntegral <$> ifNameToIndex (T.unpack interface)

applyQuick :: T.Text -> Maybe EdgeRule -> Maybe Quick -> Quick -> IO (Either ApplyError ())
applyQuick interface edge current quick = try do
  previous <- if isJust quick.exit then pure current else turnedOff interface current
  privateKey <- key quick.privateKey
  addresses <- traverse cidr quick.addresses
  let inIsland entry = any (`holds` entry) addresses
  made <- traverse (peerOf inIsland (fst <$> quick.exit)) quick.peers
  present <- indexOf interface
  when (isNothing present) (void (routed linkKind (ackFlag .|. exclusiveFlags) (newLink interface)))
  index <- indexOf interface >>= maybe (throwIO (Rejected (NoInterface interface))) pure
  existing <- kernel (deviceOf interface)
  let unmoved = Set.fromList [peer.publicKey | before <- foldMap (.peers) previous, peer <- quick.peers, peer.publicKey == before.publicKey, peer.endpoint == before.endpoint]
      known = Set.fromList (fmap (.publicKey) existing.peers)
      wanted = [if Set.member peer.publicKey unmoved && Set.member update.publicKey known then PeerUpdate{publicKey = update.publicKey, remove = update.remove, presharedKey = update.presharedKey, endpoint = Nothing, keepalive = update.keepalive, allowed = update.allowed} else update | (peer, update) <- zip quick.peers made]
      keys = Set.fromList (fmap (.publicKey) wanted)
      stale = [(peerUpdate old.publicKey){remove = True} | old <- existing.peers, Set.notMember old.publicKey keys]
      moved = [(peerUpdate update.publicKey){remove = True} | isJust previous, update <- wanted, Set.member update.publicKey known, isJust update.endpoint]
  kernel (updateDevice DeviceUpdate{interface, privateKey = Just privateKey, listenPort = fromIntegral <$> quick.listenPort, mark = Nothing, peers = stale <> moved <> wanted})
  held <- addressesOn index <$> routed dumpAddressKind dumpFlags dumpRequest
  for_ addresses (routed addressKind (ackFlag .|. createFlag .|. replaceFlag) . newAddress index)
  for_ held \entry -> unless (entry `elem` addresses) (void (routed deleteAddressKind ackFlag (newAddress index entry)))
  void (routed linkKind ackFlag (linkUp index))
  let inside = foldMap (fold . (.allowed)) wanted
      destinations = filter inIsland inside
  -- Before the routes: with an exit nothing goes around the interface from here on.
  when (isJust quick.exit) (kernel (holdInside interface quick))
  for_ destinations (routed routeKind (ackFlag .|. createFlag .|. replaceFlag) . replaceRoute index)
  routes <- routeEntries <$> routed dumpRouteKind dumpFlags dumpRequest
  for_ routes \entry ->
    when (entry.index == index && entry.protocol == 3 && entry.table == 254 && entry.destination `notElem` fmap subnetOf destinations) do
      void (routed deleteRouteKind ackFlag (replaceRoute index entry.destination))
  kernel (withChannel netfilterFamily (\channel -> transact channel (filterBatch 1 interface edge)))
 where
  addressesOn index messages = [entry | message <- messages, Just (at, entry) <- [decodeAddress message.payload], at == index]
  routeEntries messages = [entry | message <- messages, Just entry <- [decodeRoute message.payload]]

{- | Lets go of what an exit held, before anything of a configuration without one: its endpoints' names would be asked of
that exit's resolver, which may be what does not answer. The interface goes too, and its names with it. What is left of
the configuration before is nothing then.
-}
turnedOff :: T.Text -> Maybe Quick -> IO (Maybe Quick)
turnedOff interface before =
  letOut >>= \case
    Right False -> pure before
    Left _ | isNothing (before >>= (.exit)) -> pure before
    _ -> Nothing <$ (takeDown interface >>= either throwIO pure)

-- | Holds the internet inside the interface but for what the configuration of an exit leaves out.
holdInside :: T.Text -> Quick -> IO (Either NetlinkError ())
holdInside interface quick = traverse cidr (foldMap (.allowedIps) quick.peers) >>= keepInside interface []

takeDown :: T.Text -> IO (Either ApplyError ())
takeDown interface = try do
  present <- indexOf interface
  traverse_ (routed deleteLinkKind ackFlag . deleteLink) present
  void (kernel letOut)
  kernel (withChannel netfilterFamily (\channel -> transact channel (filterBatch 1 interface Nothing)))

handshakesOf :: T.Text -> IO (Map.Map T.Text Integer)
handshakesOf interface =
  deviceOf interface >>= \case
    Left _ -> pure Map.empty
    Right report -> pure (Map.fromList [(encodeKey peer.publicKey, peer.handshake * 1000) | peer <- report.peers])
