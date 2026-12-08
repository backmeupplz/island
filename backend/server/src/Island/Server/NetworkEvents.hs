module Island.Server.NetworkEvents
  ( onNetworkEvents
  ) where

import Control.Concurrent (threadDelay)
import Control.Exception (IOException, bracket, try)
import Control.Monad (forever, void)
import Data.Foldable (for_, traverse_)
import Data.Text qualified as T
import Island.Server.Env (Journal (..))
import Network.Socket (Socket, SocketOption (..), close, setSocketOption, socket, pattern GeneralFamily, pattern Raw)
import Network.Socket.ByteString (recv)
import System.Timeout (timeout)

linkGroup, ipv4AddressGroup, ipv6AddressGroup :: Int
linkGroup = 1
ipv4AddressGroup = 5
ipv6AddressGroup = 9

addMembership :: SocketOption
addMembership = SockOpt 270 1

settleFor :: Int
settleFor = 1_000_000

onNetworkEvents :: Journal -> IO () -> IO ()
onNetworkEvents journal react = do
  outcome <- try @IOException $ bracket (socket (GeneralFamily 16) Raw 0) close \events -> do
    for_ [linkGroup, ipv4AddressGroup, ipv6AddressGroup] (setSocketOption events addMembership)
    forever (void (try @IOException (recv events 65536)) >> settled events >> react)
  for_ (either Just (const Nothing) outcome) \failure -> do
    journal.write ("network events are not watched: " <> T.pack (show failure))
    forever (threadDelay maxBound)

settled :: Socket -> IO ()
settled events = timeout settleFor (try @IOException (recv events 65536)) >>= traverse_ (const (settled events))
