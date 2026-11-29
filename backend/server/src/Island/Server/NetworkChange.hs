module Island.Server.NetworkChange
  ( Step (..)
  , NetworkChange (..)
  , networkChange
  ) where

import Control.Concurrent.STM (newTVarIO, readTVarIO)
import Control.Exception (throwIO)
import Control.Monad (foldM, unless, void, when)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.Foldable (for_)
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Island.Core.Roster (Roster (..), rosterDigest)
import Island.Server.Catchup (catchUp)
import Island.Server.Config (Trusting (..), readConfig)
import Island.Server.Env (stderrJournal)
import Island.Server.HubService (HubClient (..), withHub)
import Island.Server.Network (Network (..), changesBetween, content, decodeNetwork, encodeNetwork, following, loadNetwork, networkDigest)
import Island.Server.Offline (Signer, confirmed, readSigner)
import Island.Server.Roster (RosterProblem (..), Trust, Verified (..), carrying, checkTrust, countersign, decodeSigned, signRoster, verifySigned)
import Island.Server.Trust (trustOf)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire

data Step
  = Showing
  | Proposing FilePath
  | Approving FilePath

data NetworkChange = NetworkChange
  { trustFile :: FilePath
  , signers :: [Signer]
  , from :: Maybe FilePath
  , out :: Maybe FilePath
  , step :: Step
  }

failing :: T.Text -> IO a
failing = throwIO . userError . T.unpack

hex :: ByteString.ByteString -> T.Text
hex = TE.decodeUtf8 . Base16.encode

networkChange :: NetworkChange -> IO ()
networkChange request = do
  trusting <- readConfig request.trustFile >>= either failing pure
  either failing pure (checkTrust trusting.lockKeys trusting.recoveryKey trusting.rosterDigest)
  let trust = trustOf trusting
      hub = (trusting.hubAddress, trusting.deliverPort)
  held <- newTVarIO Nothing
  catchUp trust stderrJournal hub held
  current <- readTVarIO held
  verified <- maybe (failing "the hub holds no roster yet, so there is no network to change") pure current
  base <- inForce request verified
  TIO.putStrLn ("the hub holds roster version " <> T.pack (show verified.roster.version) <> ", verified from the pinned lock keys")
  TIO.putStrLn (if ByteString.null verified.roster.network then "the island keeps the network descriptor it started from" else "the network descriptor in force is " <> hex verified.roster.network)
  for_ base \bytes -> TIO.putStrLn ("  its digest is " <> hex (networkDigest bytes))
  case request.step of
    Showing -> pure ()
    Proposing path -> do
      before <- maybe (failing "the descriptor in force is not known here: pass it with --from") pure base
      wanted <- loadNetwork path
      inForceNow <- either (failing . T.pack . show) pure (decodeNetwork before)
      when (content inForceNow == content wanted) (failing "this descriptor changes nothing")
      let bytes = following before wanted
          candidate = Roster{version = verified.roster.version + 1, members = verified.roster.members, lockKeys = verified.roster.lockKeys, previous = rosterDigest (verified.signed ^. #roster), network = networkDigest bytes}
      described inForceNow wanted
      confirmed
      signed <- signedBy request.signers candidate
      settle request trust hub verified (carrying bytes signed)
    Approving path -> do
      proposal <- either (failing . T.pack) pure . decodeMessage =<< ByteString.readFile path
      proposed <- maybe (failing "the proposal does not decode") pure (decodeSigned proposal)
      bytes <- maybe (failing "the proposal carries no network descriptor") pure proposed.descriptor
      next <- either (failing . T.pack . show) pure (decodeNetwork bytes)
      for_ base (either (const (pure ())) (`described` next) . decodeNetwork)
      confirmed
      signed <- foldM (\signing signer -> readSigner signer >>= \(public, private) -> countersign public private signing >>= maybe (failing "the proposal could not be countersigned") pure) proposal request.signers
      settle request trust hub verified signed

inForce :: NetworkChange -> Verified -> IO (Maybe ByteString.ByteString)
inForce request verified = case (verified.descriptor, request.from) of
  (Just bytes, _) -> pure (Just bytes)
  (Nothing, Nothing) -> pure Nothing
  (Nothing, Just path) -> do
    bytes <- encodeNetwork <$> loadNetwork path
    unless (ByteString.null verified.roster.network || networkDigest bytes == verified.roster.network) (failing "the descriptor --from names is not the one in force")
    pure (Just bytes)

described :: Network -> Network -> IO ()
described before after = do
  TIO.putStrLn "this change:"
  for_ (changesBetween before after) \line -> TIO.putStrLn ("  " <> line)

signedBy :: [Signer] -> Roster -> IO Wire.SignedRoster
signedBy signers candidate = case signers of
  [] -> failing "sign with --lock or --phrase"
  first : rest -> do
    (public, private) <- readSigner first
    once <- signRoster public private candidate >>= maybe (failing "the roster could not be signed") pure
    foldM (\signing signer -> readSigner signer >>= \(otherPublic, otherPrivate) -> countersign otherPublic otherPrivate signing >>= maybe (failing "the roster could not be countersigned") pure) once rest

settle :: NetworkChange -> Trust -> (T.Text, Int) -> Verified -> Wire.SignedRoster -> IO ()
settle request trust hub verified signed =
  verifySigned trust (Just verified) signed >>= \case
    Right accepted -> do
      void (uncurry withHub hub \remote -> remote.deliver (defMessage & #roster .~ accepted.signed))
      TIO.putStrLn ("the hub took roster version " <> T.pack (show accepted.roster.version) <> ", which names network descriptor " <> hex accepted.roster.network)
    Left Incomplete -> case request.out of
      Just path -> do
        ByteString.writeFile path (encodeMessage signed)
        TIO.putStrLn ("signed once and saved to " <> T.pack path <> ": it takes effect once a second trusted lock key approves it with `island network approve --proposal " <> T.pack path <> "`")
      Nothing -> failing "this change needs a second trusted lock key or the recovery key: add one, or save the proposal with --out"
    Left UnknownSigner -> failing "this key is not trusted by the roster the hub holds"
    Left problem -> failing ("the roster would be refused: " <> T.pack (show problem))
