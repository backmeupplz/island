module Island.Server.Acme
  ( order
  ) where

import Control.Exception (IOException, try)
import Control.Monad (unless)
import Data.Aeson (FromJSON, Value, decodeStrict)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.Either.Extra (eitherToMaybe, mapLeft)
import Data.Foldable (fold, for_)
import Data.Maybe (isJust)
import Data.Text qualified as T
import GHC.Generics (Generic, Generically (..))
import Island.Server.Config (Acme (..))
import System.Directory (createDirectoryIfMissing, createDirectoryLink, listDirectory, removeDirectoryRecursive)
import System.Environment (getEnvironment)
import System.Exit (ExitCode (..))
import System.FilePath ((<.>), (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), StdStream (..), proc, waitForProcess, withCreateProcess)
import System.Timeout (timeout)

{- | Has lego order the certificate a request asks for and prove its name with the deployment's command, and answers
with the chain. Of what lego keeps, only its accounts outlast the order, in this directory: every order is a new one,
whatever became of the last. The request goes to it as PEM: lego looks for PEM anywhere in the file, and a DER request
could carry some in its key. What lego says goes to the agent's own log.
-}
order :: Acme -> FilePath -> T.Text -> ByteString.ByteString -> IO (Either T.Text ByteString.ByteString)
order acme accounts name request = withSystemTempDirectory "island-name" \work -> do
  createDirectoryIfMissing True accounts
  forgetUnregistered accounts
  createDirectoryLink accounts (work </> "accounts")
  ByteString.writeFile (work </> "request.pem") ("-----BEGIN CERTIFICATE REQUEST-----\n" <> Base64.encode request <> "\n-----END CERTIFICATE REQUEST-----\n")
  inherited <- getEnvironment
  let lego =
        (proc "lego" (fmap T.unpack (arguments (T.pack work))))
          { env = Just (("EXEC_PATH", acme.command) : filter ((/= "EXEC_PATH") . fst) inherited)
          , std_in = NoStream
          }
  outcome <- try @IOException (timeout (10 * 60 * 1_000_000) (withCreateProcess lego \_ _ _ -> waitForProcess))
  case outcome of
    Left failure -> pure (Left (T.pack (show failure)))
    Right Nothing -> pure (Left "lego took more than ten minutes")
    Right (Just (ExitFailure code)) -> pure (Left ("lego exited with " <> T.pack (show code)))
    Right (Just ExitSuccess) -> mapLeft (T.pack . show) <$> try @IOException (ByteString.readFile (work </> "certificates" </> T.unpack name <.> "crt"))
 where
  arguments work =
    ["--log.format", "text", "run", "--accept-tos", "--path", work, "--server", acme.server, "--csr", work <> "/request.pem", "--cert.name", name, "--dns", "exec"]
      <> fold [["--email", email] | Just email <- [acme.email]]
      <> fold [["--dns.resolvers", resolver] | resolver <- acme.resolvers]

newtype Account = Account {registration :: Maybe Value}
  deriving stock (Generic)
  deriving (FromJSON) via Generically Account

{- | lego writes an account down before it registers it, and afterwards only looks for the registration of one it finds
written down. So an account that never came to be registered goes, or no order would succeed again.
-}
forgetUnregistered :: FilePath -> IO ()
forgetUnregistered accounts = do
  servers <- listDirectory accounts
  for_ servers \server -> do
    held <- listDirectory (accounts </> server)
    for_ held \one -> do
      let directory = accounts </> server </> one
      written <- eitherToMaybe <$> try @IOException (ByteString.readFile (directory </> "account.json"))
      unless (or [isJust registration | Just Account{registration} <- [written >>= decodeStrict]]) (removeDirectoryRecursive directory)
