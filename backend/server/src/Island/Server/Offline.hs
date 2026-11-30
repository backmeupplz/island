module Island.Server.Offline
  ( Change (..)
  , Offline (..)
  , Signer (..)
  , offline
  , signerOption
  , readSigner
  , signedBy
  , confirmed
  ) where

import Control.Concurrent.STM (newTVarIO, readTVarIO)
import Control.Exception (bracket_, throwIO)
import Control.Monad (foldM, unless, void, when)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.Foldable (for_)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Island.Core.Phrase (PhraseError (..), entropyOf, recoverySeeds)
import Island.Core.Roster (Admitted (..), LockKey (..), Roster (..), RosterError (..), fingerprint, renamed, rosterDigest, withTrusted)
import Island.Server.Catchup (catchUp)
import Island.Server.Config (Trusting (..), readConfig)
import Island.Server.Env (stderrJournal)
import Island.Server.HubService (HubClient (..), withHub)
import Island.Server.Lock (LockPrivate (..), LockPublic (..), lockFromSeeds)
import Island.Server.Roster (RosterProblem (..), Trust (..), Verified (..), checkTrust, countersign, signRoster, verifySigned)
import Island.Server.Trust (trustOf)
import Lens.Family2 ((&), (.~), (^.))
import Options.Applicative (Parser, flag', help, long, strOption, (<|>))
import Proto.Island.V1.Island qualified as Wire
import System.FilePath ((</>))
import System.IO (hFlush, hGetEcho, hSetEcho, stdin, stdout)

data Change
  = Show
  | Approve T.Text T.Text T.Text
  | Remove T.Text
  | TrustLock FilePath Bool
  | UntrustLock T.Text
  | Rename T.Text T.Text

data Signer
  = LockFiles FilePath
  | Phrase

data Offline = Offline
  { trustFile :: FilePath
  , locks :: [Signer]
  , change :: Change
  }

signerOption :: Parser Signer
signerOption =
  LockFiles
    <$> strOption (long "lock" <> help "The directory holding the lock key to sign with")
      <|> flag' Phrase (long "phrase" <> help "Sign as the recovery key, from its 24 words typed on standard input")

offline :: Offline -> IO ()
offline request = do
  trusting <- readConfig request.trustFile >>= either (throwIO . userError . T.unpack) pure
  either (throwIO . userError . T.unpack) pure (checkTrust trusting.lockKeys trusting.recoveryKey trusting.rosterDigest)
  let trust = trustOf trusting
      hub = (trusting.hubAddress, trusting.deliverPort)
  held <- newTVarIO Nothing
  catchUp trust stderrJournal hub Nothing held
  current <- readTVarIO held
  let base = maybe Roster{version = 0, members = [], lockKeys = trust.genesis, previous = mempty, network = mempty} (.roster) current
  TIO.putStrLn ("the hub holds roster version " <> T.pack (show base.version) <> ", verified from the pinned lock keys")
  for_ current \verified -> TIO.putStrLn ("  digest " <> TE.decodeUtf8 (Base16.encode (rosterDigest (verified.signed ^. #roster))))
  describe base
  edited <- edit base request.change
  for_ edited \next -> do
    let candidate = Roster{version = base.version + 1, members = next.members, lockKeys = next.lockKeys, previous = foldMap (rosterDigest . (^. #roster) . (.signed)) current, network = base.network}
    TIO.putStrLn "this change:"
    changes base candidate
    confirmed
    signed <- signedBy request.locks candidate
    checked <- verifySigned trust current signed
    case checked of
      Right _ -> pure ()
      Left UnknownSigner -> throwIO (userError "this key is not trusted by the roster the hub holds")
      Left Incomplete -> throwIO (userError "this change to the lock keys needs a second trusted lock key, or the recovery key")
      Left problem -> throwIO (userError ("the roster would be refused: " <> show problem))
    void (uncurry withHub hub \remote -> remote.deliver (defMessage & #roster .~ signed))
    TIO.putStrLn ("the hub took roster version " <> T.pack (show candidate.version))

edit :: Roster -> Change -> IO (Maybe Roster)
edit base = \case
  Show -> pure Nothing
  Approve key name address -> do
    when (any (\member -> member.publicKey == key) base.members) (throwIO (userError "this device is already in the roster"))
    pure (Just (withMembers base (base.members <> [Admitted{name, publicKey = key, address, approvedBy = mempty}])))
  Remove key -> do
    unless (any (\member -> member.publicKey == key) base.members) (throwIO (userError "this device is not in the roster"))
    pure (Just (withMembers base (filter (\member -> member.publicKey /= key) base.members)))
  TrustLock directory recovery -> do
    added <- (\public name -> LockKey{ed25519 = public.ed25519, mlDsa = public.mlDsa, name, recovery}) <$> readPublic directory <*> (T.strip <$> TIO.readFile (directory </> "name"))
    when (any (\key -> fingerprint key == fingerprint added) base.lockKeys) (throwIO (userError "this lock key is already trusted"))
    pure (Just (withLocks base (withTrusted added base.lockKeys)))
  UntrustLock hex -> do
    let kept = filter (\key -> hexOf key /= T.toLower hex) base.lockKeys
    when (length kept == length base.lockKeys) (throwIO (userError "no trusted lock key has this fingerprint"))
    pure (Just (withLocks base kept))
  Rename key name -> do
    next <- either (throwIO . userError . T.unpack . renameProblem) pure (renamed key name base)
    when (next.members == base.members) (throwIO (userError "this device already has this name"))
    pure (Just next)

renameProblem :: RosterError -> T.Text
renameProblem = \case
  NotAMember _ -> "this device is not in the roster"
  DuplicateMember _ -> "another member already has this name"
  _ -> "a name is at most 64 printable ASCII characters, with at least one letter or digit"

withMembers :: Roster -> [Admitted] -> Roster
withMembers roster members = Roster{version = roster.version, members, lockKeys = roster.lockKeys, previous = roster.previous, network = roster.network}

withLocks :: Roster -> [LockKey] -> Roster
withLocks roster lockKeys = Roster{version = roster.version, members = roster.members, lockKeys, previous = roster.previous, network = roster.network}

confirmed :: IO ()
confirmed = do
  TIO.putStr "type yes to sign it: "
  hFlush stdout
  answer <- T.strip <$> TIO.getLine
  unless (answer == "yes") (throwIO (userError "not signed"))

describe :: Roster -> IO ()
describe roster = do
  for_ roster.members \member -> TIO.putStrLn ("  member " <> member.name <> " " <> member.address <> " " <> member.publicKey)
  for_ roster.lockKeys \key -> TIO.putStrLn ("  lock key " <> key.name <> (if key.recovery then " (recovery)" else "") <> " " <> hexOf key)

changes :: Roster -> Roster -> IO ()
changes before after = do
  for_ renamedMembers \(was, member) -> TIO.putStrLn ("  member " <> was.name <> " is renamed " <> member.name)
  for_ renamedLocks \(was, key) -> TIO.putStrLn ("  lock key " <> was.name <> " is renamed " <> key.name)
  for_ [member | member <- after.members, member `notElem` before.members, not (renamedMember member)] \member -> TIO.putStrLn ("  + member " <> member.name <> " " <> member.address <> " " <> member.publicKey)
  for_ [member | member <- before.members, member `notElem` after.members, not (renamedMember member)] \member -> TIO.putStrLn ("  - member " <> member.name <> " " <> member.address <> " " <> member.publicKey)
  for_ [key | key <- after.lockKeys, key `notElem` before.lockKeys, not (renamedLock key)] \key -> TIO.putStrLn ("  + lock key " <> key.name <> (if key.recovery then " (recovery)" else "") <> " " <> hexOf key)
  for_ [key | key <- before.lockKeys, key `notElem` after.lockKeys, not (renamedLock key)] \key -> TIO.putStrLn ("  - lock key " <> key.name <> (if key.recovery then " (recovery)" else "") <> " " <> hexOf key)
 where
  renamedMembers = [(was, member) | was <- before.members, member <- after.members, was.publicKey == member.publicKey, was.address == member.address, was.approvedBy == member.approvedBy, was.name /= member.name]
  renamedLocks = [(was, key) | was <- before.lockKeys, key <- after.lockKeys, fingerprint was == fingerprint key, was.recovery == key.recovery, was.name /= key.name]
  renamedMember member = any (\(was, now) -> member == was || member == now) renamedMembers
  renamedLock key = any (\(was, now) -> key == was || key == now) renamedLocks

hexOf :: LockKey -> T.Text
hexOf = TE.decodeUtf8 . Base16.encode . fingerprint

readPublic :: FilePath -> IO LockPublic
readPublic directory = LockPublic <$> ByteString.readFile (directory </> "ed25519.pub") <*> ByteString.readFile (directory </> "ml-dsa.pub")

readSigner :: Signer -> IO (LockPublic, LockPrivate)
readSigner = \case
  LockFiles directory -> readLock directory
  Phrase -> do
    TIO.putStr "type the 24 words of the recovery phrase: "
    hFlush stdout
    echoing <- hGetEcho stdin
    typed <- bracket_ (hSetEcho stdin False) (hSetEcho stdin echoing) TIO.getLine
    TIO.putStrLn ""
    entropy <- either (throwIO . userError . T.unpack . phraseProblem) pure (entropyOf typed)
    lockFromSeeds (recoverySeeds entropy) >>= maybe (throwIO (userError "the recovery phrase did not make a lock key")) pure

signedBy :: [Signer] -> Roster -> IO Wire.SignedRoster
signedBy signers candidate = case signers of
  [] -> throwIO (userError "sign with --lock or --phrase")
  first : rest -> do
    (public, private) <- readSigner first
    once <- signRoster public private candidate >>= maybe (throwIO (userError "the roster could not be signed")) pure
    foldM (\signing signer -> readSigner signer >>= \(otherPublic, otherPrivate) -> countersign otherPublic otherPrivate signing >>= maybe (throwIO (userError "the roster could not be countersigned")) pure) once rest

phraseProblem :: PhraseError -> T.Text
phraseProblem = \case
  WrongLength count -> "a recovery phrase has 24 words, not " <> T.pack (show count)
  UnknownWord word -> "\"" <> word <> "\" is not a word of the recovery phrase list"
  BadChecksum -> "these words are not a recovery phrase; check them for a typo"

readLock :: FilePath -> IO (LockPublic, LockPrivate)
readLock directory = (,) <$> readPublic directory <*> (LockPrivate <$> ByteString.readFile (directory </> "ed25519.key") <*> ByteString.readFile (directory </> "ml-dsa.key"))
