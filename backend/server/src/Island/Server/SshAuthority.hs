module Island.Server.SshAuthority
  ( Authority (..)
  , openAuthority
  , authorityKey
  , Request (..)
  , issue
  , revocationList
  ) where

import Control.Concurrent (MVar, newMVar, withMVar)
import Control.Concurrent.STM (TVar, atomically, newTVarIO, readTVarIO, writeTVar)
import Control.Exception (IOException, try)
import Control.Monad (unless)
import Data.Aeson (eitherDecodeStrict, encode)
import Data.ByteString qualified as ByteString
import Data.ByteString.Lazy qualified as Lazy
import Data.Either (fromRight)
import Data.Either.Extra (eitherToMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Data.Word (Word64)
import Island.Core.Ssh (Certificate (..), Fleet (..), Holder (..), Issued (..), Kind (..), certifies, keyIdOf, parseCertificate, principalsOf, renderPublicKey, revoked, validity, validityArgument)
import Island.Server.Env (Journal (..))
import Island.Server.Pairs (durably)
import Island.Server.SshKeygen (keygen, makeKey, readPublicKey)
import System.Directory (createDirectoryIfMissing)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Posix.Files (ownerModes, setFileMode)

data Authority = Authority
  { directory :: FilePath
  , journal :: Journal
  , issuing :: MVar ()
  , making :: MVar ()
  , listed :: TVar (Maybe ([Word64], ByteString.ByteString))
  }

openAuthority :: Journal -> FilePath -> IO Authority
openAuthority journal directory = do
  issuing <- newMVar ()
  making <- newMVar ()
  listed <- newTVarIO Nothing
  let authority = Authority{directory, journal, issuing, making, listed}
  authorityKey authority >>= either (\problem -> journal.write ("the SSH certificate authority is not ready: " <> problem)) (const (pure ()))
  pure authority

authorityKey :: Authority -> IO (Either T.Text ByteString.ByteString)
authorityKey authority = withMVar authority.making \_ -> do
  createDirectoryIfMissing True authority.directory
  setFileMode authority.directory ownerModes
  made <- makeKey (authority.directory </> "ca") "island"
  either (pure . Left) (const (readPublicKey (authority.directory </> "ca.pub"))) made

ledgerOf :: Authority -> IO [Issued]
ledgerOf authority = either (const []) (fromRight [] . eitherDecodeStrict) <$> try @IOException (ByteString.readFile (authority.directory </> "issued.json"))

data Request = Request
  { holder :: Holder
  , kind :: Kind
  , key :: ByteString.ByteString
  }

issue :: Authority -> Fleet -> Request -> Word64 -> IO (Either T.Text (T.Text, Certificate))
issue authority fleet Request{holder, kind, key = raw} now = case principalsOf fleet.domain kind holder of
  Nothing -> pure (Left "no certificate of this kind for this holder")
  Just principals -> withMVar authority.issuing \_ -> do
    ledger <- ledgerOf authority
    let serial = 1 + foldr (max . (.serial)) 0 ledger
        window = validity now kind
    signed <- withSystemTempDirectory "island-ssh" \work -> do
      TIO.writeFile (work </> "key.pub") (renderPublicKey raw <> "\n")
      outcome <-
        keygen
          ( ["-q", "-s", T.pack (authority.directory </> "ca"), "-I", keyIdOf holder serial, "-n", T.intercalate "," principals, "-V", validityArgument window, "-z", T.pack (show serial)]
              <> ["-h" | kind == Host]
              <> [T.pack (work </> "key.pub")]
          )
      case outcome of
        Left problem -> pure (Left problem)
        Right () -> do
          text <- T.strip . TE.decodeLatin1 <$> ByteString.readFile (work </> "key-cert.pub")
          pure (maybe (Left "ssh-keygen wrote a certificate that does not parse") (Right . (text,)) (eitherToMaybe (parseCertificate text)))
    ca <- authorityKey authority
    case (signed, ca) of
      (Right (text, certificate), Right key)
        | certifies key raw kind certificate && certificate.principals == principals -> do
            let kept = filter (\issued -> issued.validBefore > now) ledger <> [Issued{serial, holder = holder.key, kind, principals, validBefore = certificate.validBefore}]
            durably (authority.directory </> "issued.json") (Lazy.toStrict (encode kept))
            authority.journal.write ("issued an SSH " <> T.toLower (T.pack (show kind)) <> " certificate " <> keyIdOf holder serial)
            pure (Right (text, certificate))
      (Left problem, _) -> pure (Left problem)
      (_, Left problem) -> pure (Left problem)
      _ -> pure (Left "ssh-keygen wrote a certificate for something else")

revocationList :: Authority -> Fleet -> Word64 -> IO (Either T.Text ByteString.ByteString)
revocationList authority fleet now = do
  serials <- revoked now fleet <$> ledgerOf authority
  readTVarIO authority.listed >>= \case
    Just (held, bytes) | held == serials -> pure (Right bytes)
    _ -> withSystemTempDirectory "island-krl" \work -> do
      TIO.writeFile (work </> "spec") (T.unlines ["serial: " <> T.pack (show serial) | serial <- serials])
      outcome <- keygen ["-q", "-k", "-f", T.pack (work </> "krl"), "-s", T.pack (authority.directory </> "ca.pub"), T.pack (work </> "spec")]
      case outcome of
        Left problem -> pure (Left problem)
        Right () -> do
          bytes <- ByteString.readFile (work </> "krl")
          atomically (writeTVar authority.listed (Just (serials, bytes)))
          unless (null serials) (authority.journal.write ("the SSH revocation list holds " <> T.pack (show (length serials)) <> " certificates"))
          pure (Right bytes)
