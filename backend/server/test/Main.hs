module Main (main) where

import Data.ByteString qualified as ByteString
import Data.Char (isDigit, isHexDigit, isUpper)
import Data.Foldable (for_)
import Data.Either (isLeft)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Approval (approvalTests)
import Candidates (candidateTests)
import Descriptor (networkTests)
import Island.Server.Certificate (ensureCertificate, fingerprintFile)
import Island.Server.Config (TunnelPeer (..))
import Island.Server.Install (Unit (..), parseMachine, parsePeer, renderUnit)
import Hedgehog.Range qualified as Range
import Island.Server.Kem
import Peculiar.Rpc qualified as Rpc
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Island.Server.Lock (LockPublic (..), lockFromSeeds, sign, verify)

main :: IO ()
main = defaultMain [checkParallel $$discover, checkParallel networkTests, checkParallel candidateTests, checkParallel approvalTests]

prop_kem_agrees :: Property
prop_kem_agrees = withTests 20 $ property do
  (public, private) <- evalEither =<< evalIO keyPair
  ByteString.length public === publicKeyLength
  encapsulated <- evalEither =<< evalIO (encapsulate public)
  ByteString.length encapsulated.ciphertext === ciphertextLength
  secret <- evalEither =<< evalIO (decapsulate private encapsulated.ciphertext)
  secret === encapsulated.secret
  ByteString.length secret === 32

prop_kem_refuses_wrong_lengths :: Property
prop_kem_refuses_wrong_lengths = withTests 1 $ property do
  refused <- evalIO (encapsulate (ByteString.replicate 32 0))
  either (=== WrongLength) (const failure) (fmap (const ()) refused)

prop_peer_specs_parse :: Property
prop_peer_specs_parse = withTests 1 $ property do
  parsePeer "key=bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao=,allowed=10.66.0.3/32,allowed=10.66.1.0/24,endpoint=192.0.2.1:51820,psk=/etc/island/link.psk,keepalive=1"
    === Right
      TunnelPeer
        { publicKey = "bYX56xPXN4RGNAWG9Y2MU5qsTUhEB5pEozDvEMDbPao="
        , allowedIps = ["10.66.0.3/32", "10.66.1.0/24"]
        , endpoint = Just "192.0.2.1:51820"
        , presharedKeyFile = Just "/etc/island/link.psk"
        , persistentKeepalive = Just 1
        }
  assert (isLeft (parsePeer "allowed=10.66.0.3/32"))
  assert (isLeft (parsePeer "key=k,colour=blue"))
  assert (isLeft (parsePeer "key=k,keepalive=soon"))
  assert (isLeft (parseMachine "10.66.0.3"))

prop_units_carry_the_hardening :: Property
prop_units_carry_the_hardening = withTests 1 $ property do
  let unit =
        Unit
          { name = "island-agent"
          , description = "the agent"
          , binary = "/usr/local/bin/island-agent"
          , config = "/etc/island/agent.json"
          , stateDirectories = ["island-agent", "island-names"]
          , runtimeDirectory = "island-agent"
          , preserveRuntime = True
          , capabilities = ["CAP_NET_ADMIN", "CAP_NET_BIND_SERVICE"]
          , memoryMax = Just "512M"
          , sharedDirectories = ["/var/lib/island-names"]
          }
      rendered = T.lines (renderUnit (Just "/bin/chmod") unit)
  for_
    [ "ExecStart=/usr/local/bin/island-agent run /etc/island/agent.json"
    , "ProtectSystem=strict"
    , "NoNewPrivileges=true"
    , "MemoryDenyWriteExecute=true"
    , "SystemCallFilter=@system-service"
    , "SystemCallFilter=~@resources"
    , "RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK"
    , "StateDirectory=island-agent island-names"
    , "StateDirectoryMode=0700"
    , "RuntimeDirectoryPreserve=yes"
    , "MemoryMax=512M"
    , "CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE"
    , "ExecStartPost=/bin/chmod 0755 /var/lib/island-names"
    , "WantedBy=multi-user.target"
    ]
    \line -> annotate (T.unpack line) >> assert (line `elem` rendered)

prop_certificates_are_made_once_and_load :: Property
prop_certificates_are_made_once_and_load = withTests 1 $ property do
  (first, again, written, loaded) <- evalIO $ withSystemTempDirectory "island-certificate" \directory -> do
    let certificate = directory </> "enrolment.crt"
        key = directory </> "enrolment.key"
    first <- ensureCertificate certificate key
    again <- ensureCertificate certificate key
    written <- TIO.readFile (fingerprintFile certificate)
    loaded <- Rpc.tlsFromFiles certificate key
    pure (first, again, written, either (const False) (const True) loaded)
  hex <- evalEither first
  T.length hex === 64
  assert (T.all (\char -> isDigit char || isHexDigit char && isUpper char) hex)
  again === Right hex
  written === hex <> "\n"
  assert loaded
prop_seeds_make_one_lock_key :: Property
prop_seeds_make_one_lock_key = withTests 5 $ property do
  seeds <- forAll (Gen.bytes (Range.singleton 64))
  (public, private) <- evalMaybe =<< evalIO (lockFromSeeds seeds)
  (again, _) <- evalMaybe =<< evalIO (lockFromSeeds seeds)
  again === public
  ByteString.length public.ed25519 === 32
  ByteString.length public.mlDsa === 1952
  signature <- evalMaybe =<< evalIO (sign private "island/v1 roster")
  assert =<< evalIO (verify public "island/v1 roster" signature)
  refused <- evalIO (lockFromSeeds (ByteString.take 32 seeds))
  assert (null refused)
