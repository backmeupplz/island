module Island.Core.Roster
  ( Admitted (..)
  , LockKey (..)
  , Roster (..)
  , Policy (..)
  , RosterError (..)
  , Carried (..)
  , fingerprint
  , signerOf
  , signedBytes
  , wireGuardKey
  , accept
  , admissible
  , countersigned
  , directoryBytes
  , rosterDigest
  , printableName
  , chained
  , networkChanges
  , linked
  , withTrusted
  , renamed
  ) where

import Crypto.Hash (Digest, SHA256, hash)
import Data.ByteArray (convert)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Foldable (find)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)
import Island.Core.Address (Pool (..), parseAddress, renderAddress)
import Island.Core.Mesh (label)

data Admitted = Admitted
  { name :: T.Text
  , publicKey :: T.Text
  , address :: T.Text
  , approvedBy :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data LockKey = LockKey
  { ed25519 :: ByteString.ByteString
  , mlDsa :: ByteString.ByteString
  , name :: T.Text
  , recovery :: Bool
  }
  deriving stock (Eq, Show)

data Roster = Roster
  { version :: Word64
  , members :: [Admitted]
  , lockKeys :: [LockKey]
  , previous :: ByteString.ByteString
  , network :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data Carried = Carried
  { digest :: ByteString.ByteString
  , previous :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data Policy = Policy
  { pool :: Pool
  , reservedKeys :: Set.Set T.Text
  , reservedAddresses :: Set.Set T.Text
  , minVersion :: Word64
  , pinnedDigest :: Maybe ByteString.ByteString
  }

data RosterError
  = NotNewer
  | NoLockKeys
  | MalformedLockKey
  | MalformedMember T.Text
  | ReservedMember T.Text
  | DuplicateMember T.Text
  | NeedsSecondSignature
  | NoSigner
  | Unchained
  | TooManySignatures
  | NetworkMissing
  | NetworkUnlinked
  | NotAMember T.Text
  deriving stock (Eq, Show)

fingerprint :: LockKey -> ByteString.ByteString
fingerprint key = convert (hash (key.ed25519 <> key.mlDsa) :: Digest SHA256)

signerOf :: [LockKey] -> ByteString.ByteString -> Maybe LockKey
signerOf keys signer = find (\key -> fingerprint key == signer) keys

signedBytes :: ByteString.ByteString -> ByteString.ByteString
signedBytes roster = TE.encodeUtf8 "island/v1 roster" <> ByteString.singleton 0 <> roster

directoryBytes :: ByteString.ByteString -> ByteString.ByteString
directoryBytes directory = TE.encodeUtf8 "island/v1 directory" <> ByteString.singleton 0 <> directory

countersigned :: [LockKey] -> [LockKey] -> Bool -> Roster -> Either RosterError ()
countersigned trusted signers moved candidate
  | null distinct = Left NoSigner
  | not (moved || changed) = Right ()
  | any (.recovery) distinct || length distinct >= 2 = Right ()
  | otherwise = Left NeedsSecondSignature
 where
  distinct = foldr (\key kept -> if any (\other -> fingerprint other == fingerprint key) kept then kept else key : kept) [] (filter (\key -> any (\known -> fingerprint known == fingerprint key) trusted) signers)
  describe = Set.fromList . fmap (\key -> (fingerprint key, key.recovery))
  changed = describe trusted /= describe candidate.lockKeys

rosterDigest :: ByteString.ByteString -> ByteString.ByteString
rosterDigest bytes = convert (hash bytes :: Digest SHA256)

chained :: Maybe ByteString.ByteString -> [LockKey] -> Roster -> Either RosterError ()
chained current signers candidate = case current of
  Nothing -> Right ()
  Just digest
    | candidate.previous == digest || any (.recovery) signers -> Right ()
    | otherwise -> Left Unchained

networkChanges :: Maybe Roster -> Roster -> Bool
networkChanges current candidate = candidate.network /= foldMap (.network) current

linked :: Maybe Roster -> [LockKey] -> Maybe Carried -> Roster -> Either RosterError ()
linked current signers carried candidate
  | not (networkChanges current candidate) = Right ()
  | ByteString.null candidate.network = Left NetworkUnlinked
  | otherwise = case carried of
      Just descriptor
        | descriptor.digest /= candidate.network -> Left NetworkMissing
        | ByteString.null descriptor.previous -> Left NetworkUnlinked
        | ByteString.null before || descriptor.previous == before || any (.recovery) signers -> Right ()
        | otherwise -> Left NetworkUnlinked
      Nothing -> Left NetworkMissing
 where
  before = foldMap (.network) current

withTrusted :: LockKey -> [LockKey] -> [LockKey]
withTrusted added keys = filter (\key -> not (added.recovery && key.recovery)) keys <> [added]

renamed :: T.Text -> T.Text -> Roster -> Either RosterError Roster
renamed key wanted roster = case find (\member -> member.publicKey == key) roster.members of
  Nothing -> Left (NotAMember key)
  Just member -> case label name of
    Just labelled
      | not (printableName name) -> Left (MalformedMember name)
      | any (\other -> other.publicKey /= key && label other.name == Just labelled) roster.members -> Left (DuplicateMember labelled)
      | otherwise -> Right Roster{version = roster.version, members = fmap named roster.members, lockKeys = fmap (relabelled (label member.name)) roster.lockKeys, previous = roster.previous, network = roster.network}
    Nothing -> Left (MalformedMember name)
 where
  name = T.strip wanted
  named each = if each.publicKey == key then Admitted{name, publicKey = each.publicKey, address = each.address, approvedBy = each.approvedBy} else each
  relabelled was lock = if not lock.recovery && label lock.name == was then LockKey{ed25519 = lock.ed25519, mlDsa = lock.mlDsa, name, recovery = lock.recovery} else lock

wireGuardKey :: T.Text -> Bool
wireGuardKey key = case Base64.decode (TE.encodeUtf8 key) of
  Right bytes -> ByteString.length bytes == 32 && TE.decodeUtf8 (Base64.encode bytes) == key
  Left _ -> False

accept :: Policy -> Word64 -> Roster -> Either RosterError Roster
accept policy current roster
  | (if current == 0 then roster.version < 1 else roster.version /= current + 1) || roster.version < policy.minVersion = Left NotNewer
  | null roster.lockKeys || all (.recovery) roster.lockKeys = Left NoLockKeys
  | any malformedLock roster.lockKeys = Left MalformedLockKey
  | otherwise = roster <$ checkMembers roster.members
 where
  malformedLock key = ByteString.length key.ed25519 /= 32 || ByteString.length key.mlDsa /= 1952
  checkMembers admitted = do
    labels <- traverse (admissible policy) admitted
    distinct (fmap (.publicKey) admitted)
    distinct (fmap (.address) admitted)
    distinct labels
  distinct values = case firstDuplicate values of
    Just value -> Left (DuplicateMember value)
    Nothing -> Right ()
  firstDuplicate = go Set.empty
   where
    go _ [] = Nothing
    go seen (value : rest)
      | Set.member value seen = Just value
      | otherwise = go (Set.insert value seen) rest

printableName :: T.Text -> Bool
printableName name = not (T.null name) && T.length name <= 64 && T.all (\character -> character >= ' ' && character <= '~') name

admissible :: Policy -> Admitted -> Either RosterError T.Text
admissible policy member = do
  labelled <- maybe (Left (MalformedMember member.name)) Right (label member.name)
  let inPool = any (\address -> address >= policy.pool.first && address <= policy.pool.last && renderAddress address == member.address) (parseAddress member.address)
  if not (wireGuardKey member.publicKey) || not inPool || not (printableName member.name)
    then Left (MalformedMember member.name)
    else
      if Set.member member.publicKey policy.reservedKeys || Set.member member.address policy.reservedAddresses
        then Left (ReservedMember member.name)
        else Right labelled
