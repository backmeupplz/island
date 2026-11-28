module Island.Core.Quick
  ( Quick (..)
  , QuickPeer (..)
  , QuickError (..)
  , parseQuick
  , renderQuick
  , keepPeers
  ) where

import Data.Text qualified as T
import Data.Text.Read qualified as Read

data Quick = Quick
  { privateKey :: T.Text
  , addresses :: [T.Text]
  , dns :: [T.Text]
  , listenPort :: Maybe Int
  , peers :: [QuickPeer]
  }
  deriving stock (Eq, Show)

data QuickPeer = QuickPeer
  { publicKey :: T.Text
  , presharedKey :: Maybe T.Text
  , allowedIps :: [T.Text]
  , endpoint :: Maybe T.Text
  , keepalive :: Maybe Int
  }
  deriving stock (Eq, Show)

data QuickError
  = NoInterface
  | NoPrivateKey
  | NoPublicKey
  | NotANumber T.Text T.Text
  deriving stock (Eq, Show)

data Section = Section
  { kind :: T.Text
  , fields :: [(T.Text, T.Text)]
  }

parseQuick :: T.Text -> Either QuickError Quick
parseQuick text = do
  let sections = reverse (foldl' gather [] (fmap T.strip (T.lines text)))
      interfaces = [section | section <- sections, section.kind == "Interface"]
  interface <- case interfaces of
    section : _ -> Right section
    [] -> Left NoInterface
  privateKey <- maybe (Left NoPrivateKey) Right (lookup "PrivateKey" interface.fields)
  listenPort <- traverse (number "ListenPort") (lookup "ListenPort" interface.fields)
  peers <- traverse peer [section | section <- sections, section.kind == "Peer"]
  pure Quick{privateKey, addresses = list "Address" interface, dns = list "DNS" interface, listenPort, peers}
 where
  gather sections line
    | Just named <- T.stripPrefix "[" line = Section{kind = T.strip (T.dropWhileEnd (== ']') named), fields = []} : sections
    | T.null line || T.isPrefixOf "#" line = sections
    | (name, value) <- T.breakOn "=" line
    , not (T.null value)
    , section : others <- sections =
        section{fields = (T.strip name, T.strip (T.drop 1 value)) : section.fields} : others
    | otherwise = sections
  list name section = [part | value <- reverse [v | (key, v) <- section.fields, key == name], part <- fmap T.strip (T.splitOn "," value), not (T.null part)]
  number name value = case Read.decimal value of
    Right (parsed, "") -> Right parsed
    _ -> Left (NotANumber name value)
  peer section = do
    publicKey <- maybe (Left NoPublicKey) Right (lookup "PublicKey" section.fields)
    keepalive <- traverse (number "PersistentKeepalive") (lookup "PersistentKeepalive" section.fields)
    pure
      QuickPeer
        { publicKey
        , presharedKey = lookup "PresharedKey" section.fields
        , allowedIps = list "AllowedIPs" section
        , endpoint = lookup "Endpoint" section.fields
        , keepalive
        }

renderQuick :: Quick -> T.Text
renderQuick quick =
  T.unlines $
    ["[Interface]", "PrivateKey = " <> quick.privateKey]
      <> ["Address = " <> T.intercalate ", " quick.addresses | not (null quick.addresses)]
      <> ["DNS = " <> T.intercalate ", " quick.dns | not (null quick.dns)]
      <> foldMap (\port -> ["ListenPort = " <> T.pack (show port)]) quick.listenPort
      <> foldMap peer quick.peers
 where
  peer each =
    ["", "[Peer]", "PublicKey = " <> each.publicKey]
      <> foldMap (\psk -> ["PresharedKey = " <> psk]) each.presharedKey
      <> ["AllowedIPs = " <> T.intercalate ", " each.allowedIps | not (null each.allowedIps)]
      <> foldMap (\at -> ["Endpoint = " <> at]) each.endpoint
      <> foldMap (\every -> ["PersistentKeepalive = " <> T.pack (show every)]) each.keepalive

keepPeers :: Int -> Quick -> Quick
keepPeers count quick = quick{peers = take count quick.peers}
