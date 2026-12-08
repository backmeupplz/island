module Island.Core.Sampler
  ( Seen (..)
  , Sampled
  , Transition (..)
  , silentAfter
  , sample
  , aliveAt
  , concerning
  ) where

import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Island.Core.Dump (Endpoint, PeerState (..))

data Seen = Seen
  { endpoint :: Maybe Endpoint
  , handshake :: Integer
  , alive :: Bool
  }
  deriving stock (Eq, Show)

type Sampled = Map.Map T.Text Seen

data Transition
  = Moved T.Text Endpoint
  | Handshook T.Text Integer
  | Alive T.Text
  | Silent T.Text
  deriving stock (Eq, Show)

silentAfter :: Integer
silentAfter = 180

aliveAt :: Integer -> Integer -> Bool
aliveAt now handshake = handshake > 0 && now - handshake < silentAfter

sample :: Integer -> [PeerState] -> Sampled -> (Sampled, [Transition])
sample now peers before = (Map.fromList [(peer.publicKey, seenOf peer) | peer <- peers], foldMap changes peers)
 where
  seenOf peer = Seen{endpoint = peer.endpoint, handshake = peer.latestHandshake, alive = aliveAt now peer.latestHandshake}
  changes peer =
    let key = peer.publicKey
        next = seenOf peer
        previous = Map.lookup key before
     in [Moved key endpoint | Just endpoint <- [next.endpoint], fmap (.endpoint) previous /= Just next.endpoint]
          <> [Handshook key next.handshake | next.handshake > 0, maybe True ((< next.handshake) . (.handshake)) previous]
          <> [Alive key | next.alive, maybe True (not . (.alive)) previous]
          <> [Silent key | not next.alive, maybe True (.alive) previous]

concerning :: T.Text -> Transition -> Bool
concerning key = \case
  Moved peer _ -> peer == key
  Handshook peer _ -> peer == key
  Alive peer -> peer == key
  Silent peer -> peer == key
