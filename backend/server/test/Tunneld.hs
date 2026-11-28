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
import Island.Core.Netlink (Message (..), ackFlag, decodeMessages, encodeMessage)
import Island.Core.Quick (Quick (..), QuickPeer (..), keepPeers, parseQuick, renderQuick)
import Island.Server.Tunneld.Install (renderTunnelUnit, signPolicy, tunnelUnit)
import Island.Server.Tunneld.Message
import Island.Server.Tunneld.Secrets (secretDelete, secretFile, secretRead, secretWrite)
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
  decodeRequest "{\"call\":\"apply\",\"config\":\"[Interface]\",\"edge\":\"10.66.0.3\"}" === Right (Apply "[Interface]" (Just "10.66.0.3"))
  decodeRequest "{\"call\":\"kemDecapsulate\",\"handle\":7,\"ciphertext\":\"AAE=\"}" === Right (KemDecapsulate 7 (Bytes (ByteString.pack [0, 1])))
  decodeRequest "{\"call\":\"lockSign\",\"message\":\"\",\"reason\":\"Admit laptop\"}" === Right (LockSign (Bytes "") "Admit laptop")
  assert (isLeft (decodeRequest "{\"call\":\"format\"}"))
  assert (isLeft (decodeRequest "{\"call\":\"x25519\",\"private\":\"k\"}"))
  assert (isLeft (decodeRequest "[]"))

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
          , "Address = 10.66.0.10/24"
          , "DNS = 10.66.0.1"
          , ""
          , "[Peer]"
          , "PublicKey = wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g="
          , "PresharedKey = bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao="
          , "AllowedIPs = 10.66.0.0/24"
          , "Endpoint = 192.0.2.1:51820"
          , "PersistentKeepalive = 25"
          , "[Peer]"
          , "PublicKey = mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8="
          , "AllowedIPs = 10.66.0.3/32"
          ]
  config <- evalEither (parseQuick text)
  config.addresses === ["10.66.0.10/24"]
  config.dns === ["10.66.0.1"]
  fmap (.publicKey) config.peers === ["wRs65914Nvipn5KxpZYnwm7AI+kAjaWhUV55Ey5FQ1g=", "mOiXeeJ2nnJGIUHiEs7BlKeFotl7WT7r/iOyvurMzW8="]
  fmap (.presharedKey) config.peers === [Just "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=", Nothing]
  fmap (.keepalive) config.peers === [Just 25, Nothing]
  length (keepPeers 1 config).peers === 1
  assert (isLeft (parseQuick "[Peer]\nPublicKey = k"))
  assert (isLeft (parseQuick "[Interface]\nAddress = 10.66.0.10/24"))
  assert (isLeft (parseQuick "[Interface]\nPrivateKey = k\nListenPort = soon"))

prop_edges_parse_as_the_other_platforms_do :: Property
prop_edges_parse_as_the_other_platforms_do = withTests 1 $ property do
  parseEdge "" === Right Nothing
  parseEdge "10.66.0.3" === Right (Just EdgeRule{address = 0x0a420003, port = 7400})
  parseEdge "10.66.0.3:7443" === Right (Just EdgeRule{address = 0x0a420003, port = 7443})
  for_ ["0.0.0.0", "10.66.0.3:0", "10.66.0.3:65536", "10.66.0.3:", "fd00::1", "[fd00::1]:7400", "edge"] \text ->
    annotate (T.unpack text) >> assert (isLeft (parseEdge text))

prop_the_filter_is_one_transaction :: Property
prop_the_filter_is_one_transaction = withTests 1 $ property do
  let rule = Just EdgeRule{address = 0x0a420003, port = 7400}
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
