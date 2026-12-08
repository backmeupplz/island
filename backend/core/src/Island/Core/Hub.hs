module Island.Core.Hub
  ( Sighting (..)
  , hubEndpoint
  , observe
  , pairingHints
  ) where

import Data.List (find)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Island.Core.Dump (Endpoint, PeerState (..))

data Sighting = Sighting
  { endpoint :: Endpoint
  , since :: Integer
  }
  deriving stock (Eq, Show)

hubEndpoint :: T.Text -> [PeerState] -> Maybe Endpoint
hubEndpoint key peers = find (\state -> state.publicKey == key) peers >>= (.endpoint)

observe :: Integer -> Maybe Endpoint -> Maybe Sighting -> Maybe Sighting
observe now seen previous = case (seen, previous) of
  (Nothing, _) -> previous
  (Just endpoint, Just sighting) | sighting.endpoint == endpoint -> previous
  (Just endpoint, _) -> Just Sighting{endpoint, since = now}

-- | Where the edge sees each member, offered to its partners as a hint to pair directly. The hub and the declared
-- machines are fixed peers and never hints; a peer with no endpoint offers none.
pairingHints :: [T.Text] -> [PeerState] -> Map.Map T.Text Endpoint
pairingHints fixed peers = Map.fromList [(state.publicKey, endpoint) | state <- peers, state.publicKey `notElem` fixed, Just endpoint <- [state.endpoint]]
