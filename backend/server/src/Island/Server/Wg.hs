module Island.Server.Wg
  ( Wg (..)
  , WgError (..)
  , HasWg (..)
  , serialized
  , describeWgError
  ) where

import Control.Concurrent (MVar, withMVar)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Island.Core.Dump (Endpoint, PeerState)
import Island.Core.Netlink (NetlinkError)
import Island.Core.Peers (Wanted)
import Island.Core.WireGuard (Allowed)

newtype WgError
  = KernelFailed NetlinkError
  deriving stock (Eq, Show)

data Wg = Wg
  { peers :: T.Text -> IO (Either WgError [PeerState])
  , setPeer :: T.Text -> Wanted -> IO (Either WgError ())
  , removePeer :: T.Text -> T.Text -> IO (Either WgError ())
  , setKey :: T.Text -> T.Text -> T.Text -> IO (Either WgError ())
  , restartPeer :: T.Text -> T.Text -> T.Text -> IO (Either WgError ())
  -- ^ Sets the key by removing the peer and adding it again as it was, so a handshake starts at once on the new key.
  , setRoute :: T.Text -> T.Text -> T.Text -> IO (Either WgError ())
  , clearRoute :: T.Text -> T.Text -> IO (Either WgError ())
  , carry :: T.Text -> (Allowed -> Bool) -> [Allowed] -> Maybe T.Text -> IO (Either WgError ())
  -- ^ Allows these prefixes to one peer, or to none, and takes from every peer what the predicate names.
  , setEndpoint :: T.Text -> T.Text -> Endpoint -> Maybe Int -> IO (Either WgError ())
  , ownKey :: T.Text -> IO (Either WgError T.Text)
  , privateKey :: T.Text -> IO (Either WgError T.Text)
  , presharedKeys :: T.Text -> IO (Either WgError (Map.Map T.Text T.Text))
  , secret :: IO (Either WgError T.Text)
  , listenPort :: T.Text -> IO (Either WgError Int)
  , handshakeAt :: T.Text -> T.Text -> IO (Either WgError Integer)
  {- ^ A peer's latest handshake in nanoseconds since the epoch (0 for none), so one after a given moment is told apart
  from one earlier in the same second.
  -}
  }

class HasWg env where
  wg :: env -> Wg

{- | One change to WireGuard at a time among the loops that share the lock. A restarted peer is read and then written
back, so a change another loop made between the two (an endpoint, a route) would otherwise be undone.
-}
serialized :: MVar () -> Wg -> Wg
serialized lock wg =
  wg
    { setPeer = \interface -> one . wg.setPeer interface
    , removePeer = \interface -> one . wg.removePeer interface
    , setKey = \interface key -> one . wg.setKey interface key
    , restartPeer = \interface key -> one . wg.restartPeer interface key
    , setRoute = \interface key -> one . wg.setRoute interface key
    , clearRoute = \interface -> one . wg.clearRoute interface
    , carry = \interface taken internet -> one . wg.carry interface taken internet
    , setEndpoint = \interface key endpoint -> one . wg.setEndpoint interface key endpoint
    }
 where
  one :: IO a -> IO a
  one = withMVar lock . const

describeWgError :: WgError -> T.Text
describeWgError = \case
  KernelFailed reason -> "the kernel's WireGuard refused: " <> T.pack (show reason)
