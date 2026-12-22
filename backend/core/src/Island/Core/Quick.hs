module Island.Core.Quick
  ( Quick (..)
  , QuickPeer (..)
  , QuickError (..)
  , parseQuick
  , renderQuick
  , alone
  ) where

import Data.Text qualified as T
import Data.Text.Read qualified as Read
import Island.Core.Candidate (holds, parseNetwork)

data Quick = Quick
  { privateKey :: T.Text
  , addresses :: [T.Text]
  , dns :: [T.Text]
  , listenPort :: Maybe Int
  , exit :: Maybe (T.Text, T.Text)
  {- ^ The peer that carries the internet to the exit chosen, and the one that does once the neighbours are dropped, from
  the line `# Exit = <key>, <key>`: a comment, so wg-quick's own readers pass it over.
  -}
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
  | NotAnExit T.Text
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
  exit <- case list "# Exit" interface of
    [] -> Right Nothing
    [carrier, after] -> Right (Just (carrier, after))
    other -> Left (NotAnExit (T.intercalate ", " other))
  pure Quick{privateKey, addresses = list "Address" interface, dns = list "DNS" interface, listenPort, exit, peers}
 where
  gather sections line
    | Just named <- T.stripPrefix "[" line = Section{kind = T.strip (T.dropWhileEnd (== ']') named), fields = []} : sections
    | T.null line || T.isPrefixOf "#" line && not (T.isPrefixOf "# Exit =" line) = sections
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
      <> foldMap (\(carrier, after) -> ["# Exit = " <> carrier <> ", " <> after]) quick.exit
      <> foldMap peer quick.peers
 where
  peer each =
    ["", "[Peer]", "PublicKey = " <> each.publicKey]
      <> foldMap (\psk -> ["PresharedKey = " <> psk]) each.presharedKey
      <> ["AllowedIPs = " <> T.intercalate ", " each.allowedIps | not (null each.allowedIps)]
      <> foldMap (\at -> ["Endpoint = " <> at]) each.endpoint
      <> foldMap (\every -> ["PersistentKeepalive = " <> T.pack (show every)]) each.keepalive

{- | The tunnel without its neighbours: home and the edge, its first two peers. What a neighbour carried to the exit goes to
the peer named for that: home, or one that leads nowhere, so the internet never goes around the exit. While the link to
that neighbour is alive it stays, since the exit still answers on it.
-}
alone :: Bool -> Quick -> Quick
alone answering quick = case quick.exit of
  Just (carrier, after)
    | answering, carrying@[_] <- filter ((== carrier) . (.publicKey)) neighbours -> quick{peers = kept <> carrying}
    | carrier `notElem` fmap (.publicKey) kept ->
        quick{exit = Just (after, after), peers = fmap (taking after) kept <> [nowhere after | after `notElem` fmap (.publicKey) kept]}
  _ -> quick{peers = kept}
 where
  (kept, neighbours) = splitAt 2 quick.peers
  internet = [each | Just (carrier, _) <- [quick.exit], peer <- neighbours, peer.publicKey == carrier, each <- peer.allowedIps, not (any (`contains` each) quick.addresses)]
  taking after peer = if peer.publicKey == after then peer{allowedIps = peer.allowedIps <> internet} else peer
  nowhere publicKey = QuickPeer{publicKey, presharedKey = Nothing, allowedIps = internet, endpoint = Nothing, keepalive = Nothing}

-- | Whether one network, written as an address and a prefix, holds the whole of another.
contains :: T.Text -> T.Text -> Bool
contains wide narrow = case (parseNetwork wide, parseNetwork narrow) of
  (Just outer, Just inner) -> outer `holds` inner
  _ -> False
