module Island.Server.Cli.Tunneld
  ( Tunneld (..)
  , tunneldParser
  , runTunneldCommand
  ) where

import Data.ByteString.Lazy qualified as Lazy
import Data.ByteString.Lazy.Char8 qualified as Char8
import Data.Text.IO qualified as TIO
import Island.Server.Cli.Options (installing, placementFlag)
import Island.Server.Env (stderrJournal)
import Island.Server.Install (Placement)
import Island.Server.Tunneld.Install (installTunneld, signPolicy)
import Island.Server.Tunneld.Message (Reply (..), decodeReply)
import Island.Server.Tunneld.Serve (Settings (..), ask, runTunneld)
import Island.Server.Tunneld.Watcher (watchEvents)
import Options.Applicative
import System.Exit (exitFailure)
import System.IO (BufferMode (..), hSetBuffering, stderr, stdout)

data Tunneld
  = Run Settings
  | Install Placement FilePath
  | Policy
  | Call FilePath
  | Watch FilePath

socketOption :: Parser FilePath
socketOption = strOption (long "socket" <> value "/run/island/tunnel.sock" <> help "The helper's socket")

tunneldParser :: Parser Tunneld
tunneldParser =
  hsubparser
    ( command "run" (info (Run <$> settings) (progDesc "Serve the app's tunnel, keys and lock key on a socket for the group island"))
        <> command "install" (info (Install <$> placementFlag <*> strOption (long "binary" <> value "/usr/local/bin/island" <> help "Where the helper's program is kept")) (progDesc "Install the helper as a systemd service, make the group island and add the invoking user to it"))
        <> command "policy" (info (pure Policy) (progDesc "Print the polkit action that guards every lock-key signature"))
        <> command "call" (info (Call <$> socketOption) (progDesc "Send one JSON request from standard input and print the reply"))
        <> command "watch" (info (Watch <$> socketOption) (progDesc "Print each event the helper pushes, one JSON object a line"))
    )
 where
  settings =
    Settings
      <$> socketOption
      <*> strOption (long "interface" <> value "island" <> help "The WireGuard interface the helper owns")
      <*> strOption (long "state" <> value "/var/lib/island-tunnel" <> help "Where the lock keys are kept, readable by root alone")
      <*> optional (strOption (long "pkcheck" <> help "polkit's pkcheck, when it is not on the search path"))
      <*> strOption (long "group" <> value "island" <> help "The group that may use the socket")
      <*> option auto (long "forget-after" <> value 300 <> help "Seconds without a word from the app before direct neighbours are dropped")

runTunneldCommand :: Tunneld -> IO ()
runTunneldCommand = \case
  Run settings -> runTunneld stderrJournal settings
  Install placement binary -> installing (installTunneld placement binary)
  Policy -> TIO.putStr signPolicy
  Call path -> do
    request <- Lazy.getContents
    ask path request >>= \case
      Left problem -> TIO.hPutStrLn stderr problem >> exitFailure
      Right reply -> do
        Char8.putStrLn reply
        case decodeReply reply of
          Right (Failed _ _) -> exitFailure
          Right _ -> pure ()
          Left problem -> TIO.hPutStrLn stderr problem >> exitFailure
  Watch path -> do
    hSetBuffering stdout LineBuffering
    watchEvents path Char8.putStrLn >>= either (\problem -> TIO.hPutStrLn stderr problem >> exitFailure) pure
