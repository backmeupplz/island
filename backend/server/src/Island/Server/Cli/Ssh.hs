module Island.Server.Cli.Ssh
  ( Ssh
  , sshParser
  , runSsh
  ) where

import Island.Server.Env (stderrJournal)
import Island.Server.SshMachine (Keeping (..), keepCertified, principalsFile)
import Options.Applicative

data Ssh
  = Keep Keeping
  | Principals FilePath

sshParser :: Parser Ssh
sshParser =
  hsubparser
    ( command "run" (info (Keep <$> keeping) (progDesc "Keep this machine's SSH certificates from the hub: the host certificate, a user certificate for each given user, the certificate authority and the revocation list"))
        <> command "principals" (info (Principals <$> strArgument (metavar "ACCESS" <> help "A JSON list of {principal, command, from}")) (progDesc "Print an AuthorizedPrincipalsFile for one user"))
    )
 where
  keeping =
    Keeping
      <$> strOption (long "hub" <> help "The hub's island address")
      <*> option auto (long "port" <> value 740 <> help "The hub's port for Hub")
      <*> strOption (long "state" <> value "/var/lib/island-ssh" <> help "Where the certificates, the authority and the revocation list are kept")
      <*> optional (strOption (long "host-key" <> help "The host's ed25519 private key file; its .pub beside it is certified"))
      <*> many (strOption (long "user" <> help "A local user given a key and a certificate as this machine"))
      <*> option auto (long "every" <> value 10 <> help "Seconds between rounds")

runSsh :: Ssh -> IO ()
runSsh = \case
  Keep keeping -> keepCertified stderrJournal keeping
  Principals path -> principalsFile path
