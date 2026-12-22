{-# LANGUAGE TemplateHaskell #-}

module Main (main) where

import Data.Bits ((.&.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Lazy qualified as Lazy
import Data.Either (isLeft)
import Data.Foldable (for_)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.EdgeFilter (EdgeRule (..), filterBatch, parseEdge)
import Island.Core.Netlink (Message (..), ackFlag, decodeMessages, encodeMessage, touched)
import Island.Core.Links (age, alive, changes, homeOf, named, started)
import Island.Core.Quick (Quick (..), QuickPeer (..), alone, parseQuick, renderQuick)
import Island.Server.Tunneld.Install (renderTunnelUnit, signPolicy, tunnelUnit)
import Island.Server.Env (Journal (..))
import Island.Server.Tunneld.Logbook (Entry (..), logLimit, newLogbook, readLog, record, setWantedBy, wantedBy)
import Island.Server.Tunneld.Message
import Island.Server.Tunneld.Secrets (secretDelete, secretFile, secretRead, secretWrite)
import Island.Server.Tunneld.Wake (resumed)
import System.IO.Temp (withSystemTempDirectory)

main :: IO ()
main = defaultMain [checkParallel $$discover]

word :: Gen T.Text
word = Gen.text (Range.linear 1 24) Gen.alphaNum

bytes :: Gen Bytes
bytes = Bytes <$> Gen.bytes (Range.linear 0 128)

pair :: Gen Pair
pair = Pair <$> bytes <*> bytes

request :: Gen Request
request =
  Gen.choice
    [ Apply <$> Gen.text (Range.linear 0 200) Gen.unicode <*> Gen.maybe word
    , pure Down
    , pure Running
    , pure Handshakes
    , pure KeyPair
    , PublicKey <$> word
    , Agree <$> word <*> word
    , pure KemKeyPair
    , KemEncapsulate <$> bytes
    , KemDecapsulate <$> Gen.word64 Range.linearBounded <*> bytes
    , pure LockPublic
    , pure LockCreate
    , LockSign <$> bytes <*> Gen.text (Range.linear 0 60) Gen.unicode
    , LockVerify <$> pair <*> bytes <*> pair
    , SeedsPublic <$> bytes
    , SeedsSign <$> bytes <*> bytes
    , SecretRead <$> word
    , SecretWrite <$> word <*> Gen.text (Range.linear 0 200) Gen.unicode
    , SecretDelete <$> word
    , pure Wanted
    , SetWanted <$> Gen.bool
    , pure State
    , Log <$> word <*> Gen.text (Range.linear 0 200) Gen.unicode <*> Gen.bool
    , pure ReadLog
    , pure LastError
    , pure Watch
    ]

reply :: Gen Reply
reply =
  Gen.choice
    [ pure Done
    , Digest <$> Gen.maybe word
    , Seen . Map.fromList <$> Gen.list (Range.linear 0 5) ((,) <$> word <*> Gen.integral (Range.linear 0 4_000_000_000_000))
    , Made <$> word <*> word
    , Public <$> word
    , Shared <$> bytes
    , KemMade <$> Gen.word64 Range.linearBounded <*> bytes
    , Sealed <$> bytes <*> bytes
    , Secret <$> bytes
    , Lock <$> Gen.maybe pair
    , Signed <$> pair
    , Valid <$> Gen.bool
    , Kept <$> Gen.maybe (Gen.text (Range.linear 0 200) Gen.unicode)
    , Started <$> Gen.bool
    , Choice <$> Gen.bool
    , Shown <$> word
    , Logged <$> Gen.text (Range.linear 0 400) Gen.unicode
    , Missed <$> Gen.maybe word
    , pure Watching
    , Failed <$> Gen.enumBounded <*> Gen.text (Range.linear 0 60) Gen.unicode
    ]

prop_requests_roundtrip :: Property
prop_requests_roundtrip = withTests 500 $ property do
  sent <- forAll request
  decodeRequest (encodeRequest sent) === Right sent

prop_replies_roundtrip :: Property
prop_replies_roundtrip = withTests 500 $ property do
  sent <- forAll reply
  decodeReply (encodeReply sent) === Right sent

prop_frames_carry_their_length :: Property
prop_frames_carry_their_length = property do
  body <- forAll (Gen.bytes (Range.linear 0 4096))
  let framed = Lazy.toStrict (frame (Lazy.fromStrict body))
  frameLength (ByteString.take 4 framed) === Right (ByteString.length body)
  ByteString.drop 4 framed === body

prop_frames_are_bounded :: Property
prop_frames_are_bounded = withTests 1 $ property do
  frameLength (ByteString.pack [0, 0x80, 0, 1]) === Left (TooLong 8_388_609)
  frameLength (ByteString.pack [0, 0]) === Left ShortHeader

prop_requests_match_the_app :: Property
prop_requests_match_the_app = withTests 1 $ property do
  decodeRequest "{\"call\":\"apply\",\"config\":\"[Interface]\",\"edge\":\"10.20.0.3\"}" === Right (Apply "[Interface]" (Just "10.20.0.3"))
  decodeRequest "{\"call\":\"kemDecapsulate\",\"handle\":7,\"ciphertext\":\"AAE=\"}" === Right (KemDecapsulate 7 (Bytes (ByteString.pack [0, 1])))
  decodeRequest "{\"call\":\"lockSign\",\"message\":\"\",\"reason\":\"Admit laptop\"}" === Right (LockSign (Bytes "") "Admit laptop")
  assert (isLeft (decodeRequest "{\"call\":\"format\"}"))
  assert (isLeft (decodeRequest "{\"call\":\"x25519\",\"private\":\"k\"}"))
  assert (isLeft (decodeRequest "[]"))

pushed :: Gen Pushed
pushed =
  Gen.choice
    [ StateChanged <$> word
    , LinkChanged <$> word <*> Gen.integral (Range.linear 0 4_000_000_000_000)
    , pure Woke
    , LogWritten <$> Gen.text (Range.linear 0 400) Gen.unicode
    ]

prop_the_state_and_log_events_roundtrip :: Property
prop_the_state_and_log_events_roundtrip = withTests 300 $ property do
  sent <- forAll pushed
  decodePushed (encodePushed sent) === Right sent

prop_events_match_the_app :: Property
prop_events_match_the_app = withTests 1 $ property do
  decodeRequest "{\"call\":\"watch\"}" === Right Watch
  decodeReply "{\"reply\":\"watching\"}" === Right Watching
  decodePushed "{\"event\":\"state\",\"state\":\"connected\"}" === Right (StateChanged "connected")
  encodePushed (LinkChanged "wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=" 1_796_733_575) === "{\"event\":\"link\",\"handshake\":1796733575,\"key\":\"wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=\"}"
  decodePushed "{\"event\":\"wake\"}" === Right Woke
  decodePushed "{\"event\":\"log\",\"line\":\"2026-12-08T10:00:00.000+01:00 tunnel tunnel: started\"}" === Right (LogWritten "2026-12-08T10:00:00.000+01:00 tunnel tunnel: started")
  assert (isLeft (decodePushed "{\"event\":\"sleep\"}"))

prop_logind_waking_is_a_resume :: Property
prop_logind_waking_is_a_resume = withTests 1 $ property do
  let signal asleep = "{\"type\":\"signal\",\"sender\":\":1.4\",\"path\":\"/org/freedesktop/login1\",\"interface\":\"org.freedesktop.login1.Manager\",\"member\":\"PrepareForSleep\",\"payload\":{\"type\":\"b\",\"data\":[" <> asleep <> "]}}"
  assert (resumed (signal "false"))
  assert (not (resumed (signal "true")))
  assert (not (resumed "{\"member\":\"PrepareForShutdown\",\"payload\":{\"type\":\"b\",\"data\":[false]}}"))
  assert (not (resumed "not json"))

prop_link_and_address_changes_name_their_interface :: Property
prop_link_and_address_changes_name_their_interface = withTests 1 $ property do
  let announced kind = Message{kind, flags = 0, sequence = 0, port = 0, payload = ByteString.pack [2, 0, 0, 0, 7, 0, 0, 0, 0, 0, 0, 0]}
  fmap (touched . announced) [16, 17, 20, 21] === replicate 4 (Just 7)
  touched (announced 24) === Nothing
  touched Message{kind = 16, flags = 0, sequence = 0, port = 0, payload = ByteString.pack [2, 0, 0]} === Nothing

quickPeer :: Gen QuickPeer
quickPeer =
  QuickPeer
    <$> word
    <*> Gen.maybe word
    <*> Gen.list (Range.linear 0 3) word
    <*> Gen.maybe word
    <*> Gen.maybe (Gen.int (Range.linear 0 65535))

quick :: Gen Quick
quick =
  Quick
    <$> word
    <*> Gen.list (Range.linear 0 2) word
    <*> Gen.list (Range.linear 0 2) word
    <*> Gen.maybe (Gen.int (Range.linear 0 65535))
    <*> Gen.maybe ((,) <$> word <*> word)
    <*> Gen.list (Range.linear 0 4) quickPeer

prop_quick_roundtrip :: Property
prop_quick_roundtrip = withTests 300 $ property do
  config <- forAll quick
  parseQuick (renderQuick config) === Right config

prop_quick_reads_the_apps_config :: Property
prop_quick_reads_the_apps_config = withTests 1 $ property do
  let text =
        T.unlines
          [ "[Interface]"
          , "PrivateKey = yHGQiWzp1oiF2HFnsxsREDfb3dqHOaRiNW1PlH/j82M="
          , "Address = 10.20.0.10/24"
          , "DNS = 10.20.0.1"
          , ""
          , "[Peer]"
          , "PublicKey = wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g="
          , "PresharedKey = bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao="
          , "AllowedIPs = 10.20.0.0/24"
          , "Endpoint = 192.0.2.1:51820"
          , "PersistentKeepalive = 25"
          , "[Peer]"
          , "PublicKey = mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8="
          , "AllowedIPs = 10.20.0.3/32"
          ]
  config <- evalEither (parseQuick text)
  config.addresses === ["10.20.0.10/24"]
  config.dns === ["10.20.0.1"]
  fmap (.publicKey) config.peers === ["wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=", "mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8="]
  fmap (.presharedKey) config.peers === [Just "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=", Nothing]
  fmap (.keepalive) config.peers === [Just 25, Nothing]
  length (alone False config).peers === min 2 (length config.peers)
  assert (isLeft (parseQuick "[Peer]\nPublicKey = k"))
  assert (isLeft (parseQuick "[Interface]\nAddress = 10.20.0.10/24"))
  assert (isLeft (parseQuick "[Interface]\nPrivateKey = k\nListenPort = soon"))

prop_edges_parse_as_the_other_platforms_do :: Property
prop_edges_parse_as_the_other_platforms_do = withTests 1 $ property do
  parseEdge "" === Right Nothing
  parseEdge "10.20.0.3" === Right (Just EdgeRule{address = 0x0a140003, port = 7400})
  parseEdge "10.20.0.3:7443" === Right (Just EdgeRule{address = 0x0a140003, port = 7443})
  for_ ["0.0.0.0", "10.20.0.3:0", "10.20.0.3:65536", "10.20.0.3:", "fd00::1", "[fd00::1]:7400", "edge"] \text ->
    annotate (T.unpack text) >> assert (isLeft (parseEdge text))

prop_the_filter_is_one_transaction :: Property
prop_the_filter_is_one_transaction = withTests 1 $ property do
  let rule = Just EdgeRule{address = 0x0a140003, port = 7400}
      installed = filterBatch 1 "island" rule
      removed = filterBatch 1 "island" Nothing
  fmap (.kind) installed === [0x10, 0xa00, 0xa02, 0xa00, 0xa03, 0xa03] <> replicate 7 0xa06 <> [0x11]
  fmap (.kind) removed === [0x10, 0xa00, 0xa02, 0x11]
  fmap (.sequence) installed === [1 .. 14]
  decodeMessages (foldMap encodeMessage installed) === Right installed
  fmap (\message -> message.flags .&. ackFlag /= 0) installed === [False] <> replicate 12 True <> [False]

prop_the_unit_is_hardened :: Property
prop_the_unit_is_hardened = withTests 1 $ property do
  let rendered = T.lines (renderTunnelUnit (tunnelUnit "/usr/local/bin/island"))
  for_
    [ "ExecStart=/usr/local/bin/island tunneld run --group island"
    , "Group=island"
    , "ProtectSystem=strict"
    , "NoNewPrivileges=true"
    , "RuntimeDirectory=island"
    , "RuntimeDirectoryMode=0750"
    , "StateDirectory=island-tunnel"
    , "StateDirectoryMode=0700"
    , "UMask=0077"
    , "CapabilityBoundingSet=CAP_NET_ADMIN"
    , "AmbientCapabilities=CAP_NET_ADMIN"
    ]
    \line -> annotate (T.unpack line) >> assert (line `elem` rendered)
  assert (not (any (T.isPrefixOf "ProtectProc=") rendered))
  assert ("<allow_active>auth_self</allow_active>" `T.isInfixOf` signPolicy)
  assert (not ("auth_admin" `T.isInfixOf` signPolicy))
  assert ("<message>$(reason)</message>" `T.isInfixOf` signPolicy)

prop_secrets_stay_with_their_user :: Property
prop_secrets_stay_with_their_user = withTests 20 $ property do
  key <- forAll word
  value <- forAll (Gen.text (Range.linear 0 400) Gen.unicode)
  (written, read', other, removed, gone) <- evalIO $ withSystemTempDirectory "island-secrets" \state -> do
    written <- secretWrite state 1000 key value
    read' <- secretRead state 1000 key
    other <- secretRead state 1001 key
    removed <- secretDelete state 1000 key
    gone <- secretRead state 1000 key
    pure (written, read', other, removed, gone)
  written === Done
  read' === Kept (Just value)
  other === Kept Nothing
  removed === Done
  gone === Kept Nothing
  secretFile "/state" 1000 "" === Nothing
  secretFile "/state" 1000 (T.replicate 129 "k") === Nothing
  secretFile "/state" 1000 "a/b" === Just "/state/secrets-1000/612f62"

prop_links_have_roles_and_ages :: Property
prop_links_have_roles_and_ages = withTests 1 $ property do
  let peer key allowed = QuickPeer{publicKey = key, presharedKey = Nothing, allowedIps = allowed, endpoint = Nothing, keepalive = Nothing}
      home = peer "homekey1234" ["10.20.0.0/24"]
      edge = peer "edgekey5678" ["10.20.0.3/32"]
      fellow = peer "fellowkey90" ["10.20.0.11/32"]
      island = Quick{privateKey = "own", addresses = ["10.20.0.10/24"], dns = ["10.20.0.1"], listenPort = Nothing, exit = Nothing, peers = [home, edge, fellow]}
      edgeAddress = Just 0x0a140003
  fmap (.publicKey) (homeOf island) === Just "homekey1234"
  homeOf island{dns = []} === Nothing
  fmap (named island edgeAddress) island.peers === ["home homekey1", "edge edgekey5", "neighbour fellowke"]
  started island edgeAddress === "3 peers (home homekey1, edge edgekey5, neighbour fellowke); DNS stays with the network until home answers"
  changes island island edgeAddress === "nothing changed"
  changes island island{peers = [home{presharedKey = Just "fresh"}, edge]} edgeAddress === "1 removed (fellowke); key rotated for home homekey1"
  assert (alive 1000 900)
  assert (not (alive 1000 820))
  assert (not (alive 1000 0))
  age 1000 0 === "never"
  age 1000 990 === "10 s ago"
  age 1000 700 === "5 min ago"

prop_the_log_keeps_two_parts_of_a_megabyte :: Property
prop_the_log_keeps_two_parts_of_a_megabyte = withTests 1 $ property do
  (text, other, before, after) <- evalIO $ withSystemTempDirectory "island-log" \state -> do
    book <- newLogbook state Journal{write = const (pure ())}
    for_ [1 .. 30_000 :: Int] \count -> record book Entry{uid = 1000, origin = "tunnel", category = "tunnel", failed = False, message = "line " <> T.pack (show count) <> " " <> T.replicate 60 "x"}
    record book Entry{uid = 1000, origin = "app", category = "follow", failed = True, message = "the last line"}
    text <- readLog book 1000
    other <- readLog book 1001
    before <- wantedBy state 1000
    setWantedBy state 1000 False
    after <- wantedBy state 1000
    pure (text, other, before, after)
  assert (T.length text <= 2 * fromIntegral logLimit + 200)
  assert (T.length text > fromIntegral logLimit)
  assert (" app follow error: the last line\n" `T.isSuffixOf` text)
  assert (not ("line 1 " `T.isInfixOf` text))
  other === ""
  before === True
  after === False

prop_without_its_neighbours_the_internet_still_goes_to_the_exit_or_nowhere :: Property
prop_without_its_neighbours_the_internet_still_goes_to_the_exit_or_nowhere = withTests 1 $ property do
  let peer publicKey allowedIps = QuickPeer{publicKey, presharedKey = Nothing, allowedIps, endpoint = Nothing, keepalive = Nothing}
      exit after = Quick{privateKey = "own", addresses = ["10.20.0.10/24"], dns = ["192.168.1.5"], listenPort = Nothing, exit = Just ("machine", after), peers = [peer "home" ["10.20.0.0/24"], peer "edge" ["10.20.0.3/32"], peer "fellow" ["10.20.0.11/32"], peer "machine" ["10.20.0.2/32", "0.0.0.0/1", "::/0"]]}
      kept after = fmap (\each -> (each.publicKey, each.allowedIps)) (alone False (exit after)).peers
  kept "home" === [("home", ["10.20.0.0/24", "0.0.0.0/1", "::/0"]), ("edge", ["10.20.0.3/32"])]
  kept "nowhere" === [("home", ["10.20.0.0/24"]), ("edge", ["10.20.0.3/32"]), ("nowhere", ["0.0.0.0/1", "::/0"])]
  (alone False (exit "home")).exit === Just ("home", "home")
  alone True (exit "home") === (exit "home"){peers = filter ((`elem` ["home", "edge", "machine"]) . (.publicKey)) (exit "home").peers}
  parseQuick (renderQuick (exit "nowhere")) === Right (exit "nowhere")
  fmap (.publicKey) (homeOf (exit "home")) === Just "home"
