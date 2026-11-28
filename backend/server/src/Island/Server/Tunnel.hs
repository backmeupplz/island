module Island.Server.Tunnel
  ( TunnelError (..)
  , bringUp
  , routeSubnet
  , describeTunnelError
  ) where

import Control.Exception (Exception, IOException, throwIO, try)
import Control.Monad (unless, void, when)
import Data.Bits ((.|.))
import Data.ByteString qualified as ByteString
import Data.Maybe (isNothing)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Text.Read qualified as Read
import Data.Word (Word16, Word32)
import Island.Core.Dump (parseEndpoint)
import Island.Core.Netlink (NetlinkError (..), ackFlag, createFlag, exclusiveFlags, replaceFlag)
import Island.Core.Route (addressKind, linkKind, linkUp, newAddress, newLink, replaceRoute, routeKind)
import Island.Core.WireGuard (Allowed (..), DeviceReport (..), DeviceUpdate (..), PeerReport (..), PeerUpdate (..))
import Island.Server.Config (Tunnel (..), TunnelPeer (..))
import Island.Server.Kernel (decodeKey, deviceOf, parseIp, resolveDestination, updateDevice)
import Island.Server.Netlink (exchange, routeFamily, withChannel)
import Network.Socket (ifNameToIndex)

data TunnelError
  = KeyUnreadable FilePath
  | NotAnAddress T.Text
  | NotAnEndpoint T.Text
  | KernelRefused NetlinkError
  deriving stock (Eq, Show)
  deriving anyclass (Exception)

describeTunnelError :: TunnelError -> T.Text
describeTunnelError = \case
  KeyUnreadable path -> "the key in " <> T.pack path <> " could not be read"
  NotAnAddress text -> "not an address with a prefix: " <> text
  NotAnEndpoint text -> "not an endpoint: " <> text
  KernelRefused reason -> "the kernel refused to set up the interface: " <> T.pack (show reason)

kernel :: IO (Either NetlinkError a) -> IO a
kernel action = action >>= either (throwIO . KernelRefused) pure

refusing :: TunnelError -> Either e a -> IO a
refusing problem = either (const (throwIO problem)) pure

routing :: Word32 -> Allowed -> IO (Either NetlinkError ())
routing index entry = withChannel routeFamily \channel -> void <$> exchange channel routeKind (ackFlag .|. createFlag .|. replaceFlag) (replaceRoute index entry)

linked :: Word16 -> Word16 -> ByteString.ByteString -> IO ()
linked kind flags payload = kernel (withChannel routeFamily \channel -> void <$> exchange channel kind (ackFlag .|. flags) payload)

indexOf :: T.Text -> IO Word32
indexOf interface = ifNameToIndex (T.unpack interface) >>= maybe (throwIO (KernelRefused (NoInterface interface))) (pure . fromIntegral)

prefixed :: T.Text -> Int -> IO Allowed
prefixed text prefix = parseIp text >>= maybe (throwIO (NotAnAddress text)) (\address -> pure Allowed{address, prefix = fromIntegral prefix})

cidr :: T.Text -> IO Allowed
cidr text = case T.splitOn "/" text of
  [address, bits] | Right (prefix, "") <- Read.decimal bits, prefix <= (128 :: Int) -> prefixed address prefix
  _ -> throwIO (NotAnAddress text)

keyFrom :: FilePath -> IO ByteString.ByteString
keyFrom path = try @IOException (TIO.readFile path) >>= refusing (KeyUnreadable path) >>= refusing (KeyUnreadable path) . decodeKey

routeSubnet :: T.Text -> T.Text -> Int -> IO (Either TunnelError ())
routeSubnet interface address prefix = try do
  index <- indexOf interface
  entry <- prefixed address prefix
  kernel (routing index entry)

bringUp :: T.Text -> Tunnel -> IO (Either TunnelError ())
bringUp interface tunnel = try do
  present <- ifNameToIndex (T.unpack interface)
  when (isNothing present) (linked linkKind exclusiveFlags (newLink interface))
  index <- indexOf interface
  privateKey <- keyFrom tunnel.privateKeyFile
  kernel (updateDevice DeviceUpdate{interface, privateKey = Just privateKey, listenPort = Just (fromIntegral tunnel.listenPort), peers = []})
  own <- prefixed tunnel.address tunnel.prefix
  linked addressKind (createFlag .|. replaceFlag) (newAddress index own)
  linked linkKind 0 (linkUp index)
  existing <- kernel (deviceOf interface)
  let known = Set.fromList (fmap (.publicKey) existing.peers)
  declared <- traverse peerOf tunnel.peers
  let wanted = [peer | peer <- declared, Set.notMember peer.publicKey known]
  unless (null wanted) (kernel (updateDevice DeviceUpdate{interface, privateKey = Nothing, listenPort = Nothing, peers = wanted}))
 where
  peerOf peer = do
    publicKey <- refusing (NotAnEndpoint peer.publicKey) (decodeKey peer.publicKey)
    presharedKey <- traverse keyFrom peer.presharedKeyFile
    endpoint <- traverse resolved peer.endpoint
    allowed <- traverse cidr peer.allowedIps
    pure PeerUpdate{publicKey, remove = False, presharedKey, endpoint, keepalive = fromIntegral <$> peer.persistentKeepalive, allowed = Just allowed}
  resolved text = maybe (throwIO (NotAnEndpoint text)) (kernel . resolveDestination) (parseEndpoint text)
