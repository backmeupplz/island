module Island.Core.Links
  ( Role (..)
  , aliveFor
  , homeOf
  , roleOf
  , named
  , alive
  , age
  , changes
  , started
  ) where

import Data.Bits (shift, (.&.))
import Data.List (sortOn)
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Ord (Down (..))
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Read qualified as Read
import Data.Word (Word32)
import Island.Core.Address (Address (..), parseAddress)
import Island.Core.Quick (Quick (..), QuickPeer (..))

data Role
  = Home
  | Edge
  | Neighbour
  deriving stock (Eq, Show)

aliveFor :: Integer
aliveFor = 180

network :: T.Text -> Maybe (Word32, Int)
network text = case T.splitOn "/" text of
  [address, bits]
    | Just (Address word) <- parseAddress (T.strip address)
    , Right (prefix, "") <- Read.decimal bits
    , prefix <= 32 ->
        Just (word, prefix)
  _ -> Nothing

holds :: Word32 -> (Word32, Int) -> Bool
holds address (base, prefix) = address .&. mask == base .&. mask
 where
  mask = if prefix == 0 then 0 else shift (maxBound :: Word32) (32 - prefix)

-- | The peer that holds the resolver; with an exit, whose resolver may be anywhere, the first, which home always is.
homeOf :: Quick -> Maybe QuickPeer
homeOf quick | isJust quick.exit = listToMaybe quick.peers
homeOf quick = do
  Address resolver <- listToMaybe quick.dns >>= parseAddress . T.strip
  let fits peer = [(prefix, peer) | entry <- mapMaybe network peer.allowedIps, holds resolver entry, let prefix = snd entry]
  snd <$> listToMaybe (sortOn (Down . fst) (concatMap fits quick.peers))

roleOf :: Quick -> Maybe Word32 -> QuickPeer -> Role
roleOf quick edge peer
  | fmap (.publicKey) (homeOf quick) == Just peer.publicKey = Home
  | Just address <- edge
  , any (\(base, prefix) -> prefix == 32 && base == address) (mapMaybe network peer.allowedIps) =
      Edge
  | otherwise = Neighbour

named :: Quick -> Maybe Word32 -> QuickPeer -> T.Text
named quick edge peer =
  ( case roleOf quick edge peer of
      Home -> "home"
      Edge -> "edge"
      Neighbour -> "neighbour"
  )
    <> " "
    <> T.take 8 peer.publicKey

alive :: Integer -> Integer -> Bool
alive now handshake = handshake > 0 && now - handshake < aliveFor

age :: Integer -> Integer -> T.Text
age now handshake
  | handshake <= 0 = "never"
  | seconds < 120 = T.pack (show seconds) <> " s ago"
  | otherwise = T.pack (show (floor (fromIntegral seconds / 60 :: Double) :: Integer)) <> " min ago"
 where
  seconds = max 0 (now - handshake)

started :: Quick -> Maybe Word32 -> T.Text
started quick edge = T.pack (show (length quick.peers)) <> " peers (" <> T.intercalate ", " (fmap (named quick edge) quick.peers) <> "); " <> (if isJust quick.exit then "the internet and DNS go through the exit" else "DNS stays with the network until home answers")

changes :: Quick -> Quick -> Maybe Word32 -> T.Text
changes running wanted edge =
  if null said then "nothing changed" else T.intercalate "; " said
 where
  name = named wanted edge
  before = [(peer.publicKey, peer) | peer <- running.peers]
  after = Set.fromList (fmap (.publicKey) wanted.peers)
  added = [peer | peer <- wanted.peers, isNothing (lookup peer.publicKey before)]
  removed = [peer | peer <- running.peers, Set.notMember peer.publicKey after]
  listed = T.intercalate ", "
  said =
    ["own key changed" | running.privateKey /= wanted.privateKey]
      <> ["address now " <> listed wanted.addresses | running.addresses /= wanted.addresses]
      <> ["resolver now " <> listed wanted.dns | running.dns /= wanted.dns]
      <> [T.pack (show (length added)) <> " added (" <> listed (fmap name added) <> ")" | not (null added)]
      <> [T.pack (show (length removed)) <> " removed (" <> listed (fmap (T.take 8 . (.publicKey)) removed) <> ")" | not (null removed)]
      <> concat
        [ ["key rotated for " <> name peer | old.presharedKey /= peer.presharedKey]
            <> ["endpoint of " <> name peer <> " now " <> fromMaybe "none" peer.endpoint | old.endpoint /= peer.endpoint]
            <> ["routes of " <> name peer <> " now " <> (if null peer.allowedIps then "none" else listed peer.allowedIps) | Set.fromList old.allowedIps /= Set.fromList peer.allowedIps]
        | peer <- wanted.peers
        , Just old <- [lookup peer.publicKey before]
        ]
