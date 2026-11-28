module Island.Server.Messages
  ( hubMessage
  , peersMessage
  , neighboursMessage
  , dottedAddress
  , validKey
  ) where

import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Island.Core.Dump (Endpoint (..))
import Island.Core.Hub (Sighting (..))
import Island.Core.Mesh (label)
import Island.Core.Roster (wireGuardKey)
import Island.Server.Store (Stored (..))
import Lens.Family2 ((&), (.~))
import Network.Socket (HostAddress, hostAddressToTuple)
import Proto.Island.V1.Island qualified as Wire

hubMessage :: Sighting -> Wire.WatchHubResponse
hubMessage sighting =
  defMessage
    & #host .~ sighting.endpoint.host
    & #port .~ fromIntegral sighting.endpoint.port
    & #observedUnix .~ fromIntegral sighting.since

peersMessage :: [Stored] -> Wire.WatchPeersResponse
peersMessage admitted =
  defMessage
    & #peers
      .~ [ defMessage
             & #publicKey .~ stored.publicKey
             & #address .~ stored.address
             & #name .~ fromMaybe "" (label stored.name)
         | stored <- admitted
         ]

neighboursMessage :: T.Text -> [Stored] -> Map.Map T.Text Endpoint -> Wire.WatchMembersResponse
neighboursMessage me others seen =
  defMessage
    & #neighbours
      .~ [ defMessage
             & #name .~ fromMaybe "" (label other.name)
             & #address .~ other.address
             & #publicKey .~ other.publicKey
             & #host .~ maybe "" (.host) (Map.lookup other.publicKey seen)
             & #port .~ maybe 0 (fromIntegral . (.port)) (Map.lookup other.publicKey seen)
         | other <- others
         , other.publicKey /= me
         ]

dottedAddress :: HostAddress -> T.Text
dottedAddress host = case hostAddressToTuple host of
  (a, b, c, d) -> T.intercalate "." (fmap (T.pack . show) [a, b, c, d])

validKey :: T.Text -> Bool
validKey = wireGuardKey
