module Island.Core.Sampler
  ( Seen (..)
  , Sampled
  , Transition (..)
  , silentAfter
  , sample
  , aliveAt
  , concerning
  , revives
  ) where

import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Text qualified as T
import Island.Core.Dump (Endpoint, PeerState (..))

data Seen = Seen
  { endpoint :: !(Maybe Endpoint)
  , handshake :: !Integer
  , since :: !Integer
  , alive :: !Bool
  , silent :: !Bool
  }
  deriving stock (Eq, Show)

type Sampled = Map.Map T.Text Seen

data Transition
  = Moved T.Text Endpoint
  | Handshook T.Text Integer
  | Alive T.Text
  | Silent T.Text
  | -- | WireGuard forgot the peer, or the peer's endpoint: whatever was known of where it is no longer holds.
    Forgotten T.Text
  deriving stock (Eq, Show)

silentAfter :: Integer
silentAfter = 180

aliveAt :: Integer -> Integer -> Bool
aliveAt now handshake = handshake > 0 && now - handshake < silentAfter

sample :: Integer -> [PeerState] -> Sampled -> (Sampled, [Transition])
sample now peers before = (after, foldMap changes peers <> fmap Forgotten (Map.keys (Map.difference before after)))
 where
  after = Map.fromList [(peer.publicKey, seenOf peer) | peer <- peers]
  seenOf peer =
    let previous = Map.lookup peer.publicKey before
        alive = aliveAt now peer.latestHandshake
        since
          | alive = 0
          | otherwise = case previous of
              Just held | peer.latestHandshake >= held.handshake -> held.since
              _ -> now
     in Seen{endpoint = peer.endpoint, handshake = peer.latestHandshake, since, alive, silent = not alive && now - max since peer.latestHandshake >= silentAfter}
  changes peer =
    let key = peer.publicKey
        next = seenOf peer
        previous = Map.lookup key before
     in [Moved key endpoint | fmap (.endpoint) previous /= Just next.endpoint, Just endpoint <- [next.endpoint]]
          <> [Handshook key next.handshake | next.handshake > 0, all ((/= next.handshake) . (.handshake)) previous]
          <> [Alive key | next.alive, not (any (.alive) previous)]
          <> [Silent key | next.silent, not (any (.silent) previous)]
          <> [Forgotten key | isNothing next.endpoint, any (isJust . (.endpoint)) previous]

concerning :: T.Text -> Transition -> Bool
concerning key = \case
  Moved peer _ -> peer == key
  Handshook peer _ -> peer == key
  Alive peer -> peer == key
  Silent peer -> peer == key
  Forgotten _ -> False

-- | Only a link coming alive or moving gives a failed publish a reason to try again.
revives :: Transition -> Bool
revives = \case
  Alive _ -> True
  Moved _ _ -> True
  _ -> False
