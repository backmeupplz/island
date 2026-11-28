module Island.Core.Hub
  ( Sighting (..)
  , hubEndpoint
  , observe
  ) where

import Data.List (find)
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
