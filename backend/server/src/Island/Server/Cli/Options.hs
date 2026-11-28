module Island.Server.Cli.Options
  ( TunnelFlags (..)
  , Pins (..)
  , loaded
  , installing
  , tunnelFlags
  , pinFlags
  , machineFlags
  , placementFlag
  , buildTunnel
  , buildMachines
  , lockKeysOf
  ) where

import Control.Exception (handle, throwIO)
import Data.Aeson (FromJSON)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Text.Read qualified as Read
import Data.Word (Word64)
import Island.Server.Config (LockKeyConfig, Machine, Tunnel (..), readConfig)
import Island.Server.Env (Journal (..), stderrJournal)
import Island.Server.Install (InstallError (..), Placement (..), describeInstallError, ensurePrivateKey, lockKeyFrom, parseMachine, parsePeer)
import Options.Applicative
import System.Exit (exitFailure)
import System.IO (stderr)

data TunnelFlags = TunnelFlags
  { address :: Maybe T.Text
  , listenPort :: Int
  , privateKeyFile :: FilePath
  , peers :: [T.Text]
  }

data Pins = Pins
  { lockKeys :: [FilePath]
  , minRosterVersion :: Word64
  , recoveryKey :: Maybe T.Text
  , rosterDigest :: Maybe T.Text
  }

loaded :: (FromJSON a) => FilePath -> (a -> IO ()) -> IO ()
loaded path continue =
  readConfig path >>= \case
    Left reason -> stderrJournal.write ("the configuration could not be read: " <> reason) >> exitFailure
    Right config -> continue config

installing :: IO () -> IO ()
installing = handle \(problem :: InstallError) -> TIO.hPutStrLn stderr (describeInstallError problem) >> exitFailure

tunnelFlags :: FilePath -> Parser TunnelFlags
tunnelFlags key =
  TunnelFlags
    <$> optional (strOption (long "tunnel-address" <> metavar "ADDRESS/PREFIX" <> help "Bring up the WireGuard interface with this address; without it the host sets the interface up"))
    <*> option auto (long "listen-port" <> value 51820 <> help "The interface's WireGuard port")
    <*> strOption (long "private-key-file" <> value key <> help "The interface's private key, made here when missing")
    <*> many (strOption (long "peer" <> metavar "key=K,allowed=A/P[,endpoint=H:P][,psk=FILE][,keepalive=S]" <> help "A peer the host declares, set when the interface lacks it"))

pinFlags :: Parser Pins
pinFlags =
  Pins
    <$> many (strOption (long "lock-key" <> metavar "DIRECTORY" <> help "A trusted lock key, from the directory lock-keygen made"))
    <*> option auto (long "min-roster-version" <> value 0)
    <*> optional (strOption (long "recovery-key" <> help "The recovery key's fingerprint, in hex"))
    <*> optional (strOption (long "roster-digest" <> help "The SHA-256 of the roster at the floor, in hex"))

placementFlag :: Parser Placement
placementFlag = flag Persistent Runtime (long "runtime" <> help "Put the unit under /run/systemd/system, until the next boot")

machineFlags :: Parser [T.Text]
machineFlags = many (strOption (long "machine" <> metavar "ADDRESS=PUBLICKEY" <> help "A peer the host declares, which island never removes"))

lockKeysOf :: Pins -> IO [LockKeyConfig]
lockKeysOf pins = traverse lockKeyFrom pins.lockKeys

buildMachines :: [T.Text] -> IO [Machine]
buildMachines = either throwIO pure . traverse parseMachine

buildTunnel :: TunnelFlags -> IO (Maybe Tunnel)
buildTunnel flags = case flags.address of
  Nothing -> pure Nothing
  Just spec -> do
    (address, prefix) <- case T.splitOn "/" spec of
      [address, bits] | Right (prefix, "") <- Read.decimal bits -> pure (address, prefix)
      _ -> throwIO (Malformed "tunnel-address" spec)
    peers <- either throwIO pure (traverse parsePeer flags.peers)
    public <- ensurePrivateKey flags.privateKeyFile
    TIO.putStrLn ("public key " <> public)
    pure (Just Tunnel{privateKeyFile = flags.privateKeyFile, listenPort = flags.listenPort, address, prefix, peers})
