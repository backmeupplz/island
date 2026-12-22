{-# LANGUAGE TemplateHaskell #-}

module Main (main) where

import Data.Bits (shift, (.&.))
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Either (isLeft)
import Data.List.Extra (nubOrd, zipFrom)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Main (defaultMain)
import Hedgehog.Range qualified as Range
import Island.Core.Names
import Island.Core.Principals
import Island.Core.Ssh

main :: IO ()
main = defaultMain [checkParallel $$discover]

bytes :: Int -> Gen ByteString.ByteString
bytes size = Gen.bytes (Range.singleton size)

string :: ByteString.ByteString -> ByteString.ByteString
string body = number 4 (fromIntegral (ByteString.length body)) <> body

number :: Int -> Word64 -> ByteString.ByteString
number width value = ByteString.pack [fromIntegral (shift value (negate (8 * power)) .&. 255) | power <- reverse [0 .. width - 1]]

name :: Gen T.Text
name = Gen.text (Range.linear 1 12) (Gen.element (['a' .. 'z'] <> ['0' .. '9']))

prop_public_keys_round_trip :: Property
prop_public_keys_round_trip = property do
  raw <- forAll (bytes 32)
  parsePublicKey (renderPublicKey raw) === Right raw
  parsePublicKey (renderPublicKey raw <> " a comment") === Right raw

prop_only_whole_ed25519_keys_parse :: Property
prop_only_whole_ed25519_keys_parse = property do
  size <- forAll (Gen.filter (/= 32) (Gen.int (Range.linear 0 64)))
  raw <- forAll (bytes size)
  extra <- forAll (Gen.bytes (Range.linear 1 8))
  let encoded blob = "ssh-ed25519 " <> TE.decodeLatin1 (Base64.encode blob)
  assert (isLeft (parsePublicKey (encoded (ed25519Blob raw))))
  assert (isLeft (parsePublicKey (encoded (ed25519Blob (ByteString.take 32 (raw <> ByteString.replicate 32 0)) <> extra))))
  assert (isLeft (parsePublicKey ("ssh-rsa " <> TE.decodeLatin1 (Base64.encode (ed25519Blob (ByteString.replicate 32 1))))))

prop_certificates_read_their_fields :: Property
prop_certificates_read_their_fields = property do
  key <- forAll (bytes 32)
  signer <- forAll (bytes 32)
  serial <- forAll (Gen.word64 Range.linearBounded)
  kind <- forAll Gen.enumBounded
  keyId <- forAll name
  principals <- forAll (Gen.list (Range.linear 0 4) name)
  validAfter <- forAll (Gen.word64 Range.linearBounded)
  validBefore <- forAll (Gen.word64 Range.linearBounded)
  let body =
        string "ssh-ed25519-cert-v01@openssh.com"
          <> string "nonce"
          <> string key
          <> number 8 serial
          <> number 4 (if kind == User then 1 else 2)
          <> string (TE.encodeUtf8 keyId)
          <> string (foldMap (string . TE.encodeUtf8) principals)
          <> number 8 validAfter
          <> number 8 validBefore
          <> string ""
          <> string ""
          <> string ""
          <> string (ed25519Blob signer)
          <> string "signature"
      text = "ssh-ed25519-cert-v01@openssh.com " <> TE.decodeLatin1 (Base64.encode body)
  parsed <- evalEither (parseCertificate text)
  parsed === Certificate{key, serial, kind, keyId, principals, validAfter, validBefore, signer = ed25519Blob signer}
  assert (certifies signer key kind parsed)
  assert (isLeft (parseCertificate ("ssh-ed25519-cert-v01@openssh.com " <> TE.decodeLatin1 (Base64.encode (body <> "x")))))
  assert (isLeft (parseCertificate ("ssh-ed25519-cert-v01@openssh.com " <> TE.decodeLatin1 (Base64.encode (ByteString.take (ByteString.length body - 1) body)))))

fleetOf :: [T.Text] -> [T.Text] -> Fleet
fleetOf machineNames memberNames =
  Fleet
    { domain = "island"
    , machines = [Holder{key = "m-" <> one, name = one, address = "10.20.1." <> T.pack (show index), machine = True} | (index, one) <- zipFrom (1 :: Int) machineNames]
    , members = [Holder{key = "k-" <> one, name = T.toUpper one, address = "10.20.2." <> T.pack (show index), machine = False} | (index, one) <- zipFrom (1 :: Int) memberNames]
    }

prop_a_member_never_takes_a_machines_name :: Property
prop_a_member_never_takes_a_machines_name = property do
  machineNames <- nubOrd <$> forAll (Gen.list (Range.linear 1 4) name)
  memberNames <- nubOrd <$> forAll (Gen.list (Range.linear 0 4) name)
  let fleet = fleetOf machineNames memberNames
  for' (holders fleet) \holder ->
    if holder.machine
      then principalsOf fleet.domain Host holder === Just [holder.name, holder.name <> ".island", holder.address]
      else do
        assert (holder.name `notElem` machineNames)
        principalsOf fleet.domain Host holder === Nothing
  for' fleet.members \member -> case identify fleet member.address of
    Just holder -> holder.name === T.toLower member.name
    Nothing -> assert (T.toLower member.name `elem` machineNames)
 where
  for' list each = mapM_ each list

prop_a_name_is_certified_for_one_address :: Property
prop_a_name_is_certified_for_one_address = property do
  machineNames <- forAll (Gen.list (Range.linear 0 4) name)
  memberNames <- forAll (Gen.list (Range.linear 0 4) name)
  serviceNames <- forAll (Gen.list (Range.linear 0 6) name)
  let fleet = (fleetOf machineNames memberNames){domain = "Home.example"}
      addresses = fmap (.address) (fleet.machines <> fleet.members)
  services <- forAll (traverse (\service -> (service,) <$> Gen.element ("10.20.3.1" : addresses)) serviceNames)
  let bound = [(certified, address) | address <- "10.20.3.1" : addresses, certified <- boundTo fleet services address]
      wanted = Set.fromList (fmap (<> ".home.example") (machineNames <> memberNames <> serviceNames))
  -- Every name is somebody's, nobody's twice.
  fmap fst bound === nubOrd (fmap fst bound)
  Set.fromList (fmap fst bound) === wanted
  boundTo fleet services "10.20.9.9" === []

prop_services_come_before_machines_and_machines_before_members :: Property
prop_services_come_before_machines_and_machines_before_members = withTests 1 $ property do
  let fleet = fleetOf ["notes", "gateway"] ["notes", "gateway", "laptop"]
      services = [("Notes", "10.20.2.3"), ("notes", "10.20.1.1"), ("T3 Code", "10.20.2.3")]
  boundTo fleet services "10.20.1.1" === []
  boundTo fleet services "10.20.1.2" === ["gateway.island"]
  boundTo fleet services "10.20.2.1" === []
  boundTo fleet services "10.20.2.2" === []
  boundTo fleet services "10.20.2.3" === ["laptop.island", "notes.island", "t3-code.island"]

prop_a_certificate_is_renewed_with_a_third_of_its_lifetime_left :: Property
prop_a_certificate_is_renewed_with_a_third_of_its_lifetime_left = withTests 1 $ property do
  renewAt (0, 90 * 86400) === 60 * 86400
  renewAt (1000, 1300) === 1200

prop_removal_and_renaming_revoke_unexpired_certificates :: Property
prop_removal_and_renaming_revoke_unexpired_certificates = property do
  memberNames <- nubOrd <$> forAll (Gen.list (Range.linear 2 6) name)
  now <- forAll (Gen.word64 (Range.linear 1000 1_000_000))
  let fleet = fleetOf [] memberNames
  ledger <-
    forAll
      ( traverse
          (\(serial, holder) -> (\before -> Issued{serial, holder = holder.key, kind = User, principals = [holder.name], validBefore = before}) <$> Gen.word64 (Range.linear 0 (now * 2)))
          (zipFrom 1 (holders fleet <> holders fleet))
      )
  revoked now fleet ledger === []
  gone <- forAll (Gen.element fleet.members)
  renamed <- forAll (Gen.element fleet.members)
  let after = fleet{members = [if member == renamed then member{name = member.name <> "x"} else member | member <- fleet.members, member /= gone]}
      changed issued = issued.holder `elem` [gone.key, renamed.key]
  revoked now after ledger === [issued.serial | issued <- ledger, issued.validBefore > now, changed issued]

prop_renewal_falls_due_at_half_the_lifetime :: Property
prop_renewal_falls_due_at_half_the_lifetime = property do
  now <- forAll (Gen.word64 (Range.linear 1000 4_000_000_000))
  kind <- forAll Gen.enumBounded
  let (validAfter, validBefore) = validity now kind
      certificate = Certificate{key = "", serial = 1, kind, keyId = "", principals = [], validAfter, validBefore, signer = ""}
      half = validAfter + shift (validBefore - validAfter) (-1)
  assert (validBefore - now >= 86400)
  assert (not (renewDue now certificate))
  assert (not (renewDue (half - 1) certificate))
  assert (renewDue half certificate)

dequote :: T.Text -> Maybe (T.Text, T.Text)
dequote = go ""
 where
  go acc rest = case T.uncons rest of
    Just ('\\', more) | Just ('"', after) <- T.uncons more -> go (T.snoc acc '"') after
    Just ('"', after) -> Just (acc, after)
    Just (character, after) -> go (T.snoc acc character) after
    Nothing -> Nothing

readLine :: T.Text -> Maybe Access
readLine line = case T.breakOnEnd " " line of
  ("", principal) -> Just Access{principal, command = Nothing, from = Nothing}
  (options, principal) -> options' (T.dropEnd 1 options) Access{principal, command = Nothing, from = Nothing}
 where
  options' text access
    | T.null text = Just access
    | Just rest <- T.stripPrefix "command=\"" text = dequote rest >>= \(command, after) -> options' (T.dropWhile (== ',') after) access{command = Just command}
    | Just rest <- T.stripPrefix "from=\"" text = dequote rest >>= \(patterns, after) -> options' (T.dropWhile (== ',') after) access{from = Just (T.splitOn "," patterns)}
    | otherwise = Nothing

prop_principal_lines_read_back_as_sshd_reads_them :: Property
prop_principal_lines_read_back_as_sshd_reads_them = property do
  principal <- forAll name
  command <- forAll (Gen.maybe (Gen.filter (not . T.isSuffixOf "\\") (Gen.text (Range.linear 1 30) (Gen.element (T.unpack "abc -/\"\\'$;|.")))))
  patterns <- forAll (Gen.list (Range.linear 0 3) (Gen.text (Range.linear 1 15) (Gen.element (T.unpack "0123456789./*?!:"))))
  let access = Access{principal, command, from = if null patterns then Nothing else Just patterns}
  rendered <- evalEither (renderPrincipals [access])
  T.count "\n" rendered === 1
  readLine (T.dropEnd 1 rendered) === Just access

prop_unsafe_principal_lines_are_refused :: Property
prop_unsafe_principal_lines_are_refused = property do
  principal <- forAll name
  control <- forAll (Gen.element (T.unpack "\n\r\t\NUL\DEL"))
  assert (isLeft (renderAccess Access{principal, command = Just ("echo" <> T.singleton control), from = Nothing}))
  assert (isLeft (renderAccess Access{principal, command = Just "echo \\", from = Nothing}))
  assert (isLeft (renderAccess Access{principal = principal <> " x", command = Nothing, from = Nothing}))
  assert (isLeft (renderAccess Access{principal = "#" <> principal, command = Nothing, from = Nothing}))
  assert (isLeft (renderAccess Access{principal, command = Nothing, from = Just ["10.0.0.1\",x"]}))
