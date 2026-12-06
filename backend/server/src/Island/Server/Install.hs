module Island.Server.Install
  ( Unit (..)
  , Placement (..)
  , InstallError (..)
  , renderUnit
  , describeInstallError
  , installUnit
  , required
  , lockKeyFrom
  , parsePeer
  , parseMachine
  , ensurePrivateKey
  , hardening
  , runTool
  , placeBinary
  ) where

import Control.Exception (Exception, IOException, throwIO, try)
import Control.Monad (unless, when)
import Control.Monad.Extra (eitherM)
import Crypto.Error (CryptoFailable (..))
import Crypto.PubKey.Curve25519 qualified as Curve25519
import Data.Bits (clearBit, setBit, (.&.))
import Data.ByteArray qualified as ByteArray
import Data.ByteString qualified as ByteString
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Lazy qualified as Lazy
import Data.Foldable (for_, traverse_)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Data.Text.Read qualified as Read
import Island.Server.Config (LockKeyConfig (..), Machine (..), TunnelPeer (..))
import System.Directory (copyFile, createDirectoryIfMissing, doesFileExist, findExecutable, renameFile)
import System.Entropy (getEntropy)
import System.Environment (getExecutablePath, lookupEnv)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (hFlush, hIsTerminalDevice, stdin, stdout)
import System.Posix.Files (setFileMode)
import System.Posix.User (getEffectiveUserID)
import System.Process (readProcessWithExitCode)

data Unit = Unit
  { name :: T.Text
  , description :: T.Text
  , binary :: FilePath
  , config :: FilePath
  , stateDirectories :: [T.Text]
  , runtimeDirectory :: T.Text
  , preserveRuntime :: Bool
  , capabilities :: [T.Text]
  , memoryMax :: Maybe T.Text
  , sharedDirectories :: [FilePath]
  }

data Placement
  = Persistent
  | Runtime
  deriving stock (Eq, Show)

data InstallError
  = NotRoot
  | Missing T.Text
  | Malformed T.Text T.Text
  | NoTool T.Text
  | ToolFailed T.Text T.Text
  | Unreadable FilePath
  deriving stock (Eq, Show)
  deriving anyclass (Exception)

describeInstallError :: InstallError -> T.Text
describeInstallError = \case
  NotRoot -> "install must run as root"
  Missing flag -> "--" <> flag <> " is needed"
  Malformed flag value -> "--" <> flag <> " cannot read " <> value
  NoTool tool -> tool <> " is not on this machine"
  ToolFailed tool output -> tool <> " failed: " <> T.strip output
  Unreadable path -> T.pack path <> " cannot be read"

hardening :: [(T.Text, T.Text)]
hardening =
  [ ("ProtectSystem", "strict")
  , ("ProtectHome", "true")
  , ("PrivateTmp", "true")
  , ("PrivateDevices", "true")
  , ("NoNewPrivileges", "true")
  , ("UMask", "0077")
  , ("ProtectKernelTunables", "true")
  , ("ProtectKernelModules", "true")
  , ("ProtectKernelLogs", "true")
  , ("ProtectControlGroups", "true")
  , ("ProtectClock", "true")
  , ("ProtectHostname", "true")
  , ("ProtectProc", "invisible")
  , ("ProcSubset", "pid")
  , ("RestrictNamespaces", "true")
  , ("RestrictRealtime", "true")
  , ("RestrictSUIDSGID", "true")
  , ("LockPersonality", "true")
  , ("MemoryDenyWriteExecute", "true")
  , ("SystemCallArchitectures", "native")
  , ("SystemCallFilter", "@system-service")
  , ("SystemCallFilter", "~@resources")
  , ("TimeoutStopSec", "10")
  , ("RestrictAddressFamilies", "AF_INET AF_INET6 AF_UNIX AF_NETLINK")
  ]

renderUnit :: Maybe FilePath -> Unit -> T.Text
renderUnit chmod unit =
  T.unlines $
    [ "[Unit]"
    , "Description=" <> unit.description
    , "Wants=network-online.target"
    , "After=network-online.target"
    , ""
    , "[Service]"
    , "ExecStart=" <> T.pack unit.binary <> " run " <> T.pack unit.config
    ]
      <> [key <> "=" <> value | (key, value) <- hardening]
      <> [ "StateDirectory=" <> T.unwords unit.stateDirectories
         , "StateDirectoryMode=0700"
         , "RuntimeDirectory=" <> unit.runtimeDirectory
         , "RuntimeDirectoryMode=0700"
         ]
      <> ["RuntimeDirectoryPreserve=yes" | unit.preserveRuntime]
      <> foldMap (\limit -> ["MemoryMax=" <> limit]) unit.memoryMax
      <> [ "AmbientCapabilities=" <> T.unwords unit.capabilities
         , "CapabilityBoundingSet=" <> T.unwords unit.capabilities
         , "Restart=always"
         , "RestartSec=5"
         ]
      <> ["ExecStartPost=" <> T.pack tool <> " 0755 " <> T.pack directory | Just tool <- [chmod], directory <- unit.sharedDirectories]
      <> ["", "[Install]", "WantedBy=multi-user.target"]

required :: T.Text -> Maybe T.Text -> IO T.Text
required flag = \case
  Just value -> pure value
  Nothing -> do
    asking <- hIsTerminalDevice stdin
    unless asking (throwIO (Missing flag))
    TIO.putStr (flag <> ": ")
    hFlush stdout
    answer <- T.strip <$> TIO.getLine
    if T.null answer then required flag Nothing else pure answer

failWith :: InstallError -> IO a
failWith = throwIO

lockKeyFrom :: FilePath -> IO LockKeyConfig
lockKeyFrom directory = do
  let part file = try @IOException (ByteString.readFile (directory </> file)) >>= either (const (failWith (Unreadable (directory </> file)))) pure
  ed25519 <- part "ed25519.pub"
  mlDsa <- part "ml-dsa.pub"
  name <- T.strip . TE.decodeUtf8 <$> part "name"
  pure LockKeyConfig{name, ed25519 = TE.decodeUtf8 (Base64.encode ed25519), mlDsa = TE.decodeUtf8 (Base64.encode mlDsa), recovery = Nothing}

parseMachine :: T.Text -> Either InstallError Machine
parseMachine text = case T.breakOn "=" text of
  (address, key) | not (T.null address), Just publicKey <- T.stripPrefix "=" key, not (T.null publicKey) -> Right Machine{address, publicKey, name = Nothing}
  _ -> Left (Malformed "machine" text)

parsePeer :: T.Text -> Either InstallError TunnelPeer
parsePeer text = do
  fields <- traverse field (T.splitOn "," text)
  let values wanted = [value | (key, value) <- fields, key == wanted]
      single wanted = case values wanted of
        [] -> Right Nothing
        [value] -> Right (Just value)
        _ -> Left (Malformed "peer" text)
  publicKey <- single "key" >>= maybe (Left (Malformed "peer" text)) Right
  endpoint <- single "endpoint"
  presharedKeyFile <- fmap T.unpack <$> single "psk"
  persistentKeepalive <- single "keepalive" >>= traverse number
  pure TunnelPeer{publicKey, allowedIps = values "allowed", endpoint, presharedKeyFile, persistentKeepalive}
 where
  field part = case T.breakOn "=" part of
    (key, value) | Just rest <- T.stripPrefix "=" value, key `elem` ["key", "allowed", "endpoint", "psk", "keepalive"] -> Right (key, rest)
    _ -> Left (Malformed "peer" text)
  number value = case Read.decimal value of
    Right (seconds, "") -> Right seconds
    _ -> Left (Malformed "peer" text)

ensurePrivateKey :: FilePath -> IO T.Text
ensurePrivateKey path = do
  present <- doesFileExist path
  unless present do
    bytes <- getEntropy 32
    let clamped =
          ByteString.concat
            [ ByteString.map (.&. 248) (ByteString.take 1 bytes)
            , ByteString.take 30 (ByteString.drop 1 bytes)
            , ByteString.map (\byte -> setBit (clearBit byte 7) 6) (ByteString.drop 31 bytes)
            ]
    createDirectoryIfMissing True (takeDirectory path)
    ByteString.writeFile path (Base64.encode clamped)
    setFileMode path 0o600
  stored <- eitherM (const (failWith (Unreadable path))) pure (try @IOException (ByteString.readFile path))
  case Base64.decode (ByteString.filter (> 32) stored) of
    Right secret | CryptoPassed key <- Curve25519.secretKey secret -> pure (TE.decodeUtf8 (Base64.encode (ByteArray.convert (Curve25519.toPublic key))))
    _ -> failWith (Unreadable path)

runTool :: T.Text -> [T.Text] -> IO ()
runTool command arguments = do
  found <- findExecutable (T.unpack command) >>= maybe (failWith (NoTool command)) pure
  (code, _, err) <- readProcessWithExitCode found (fmap T.unpack arguments) ""
  when (code /= ExitSuccess) (failWith (ToolFailed command (T.pack err)))

placeBinary :: FilePath -> IO ()
placeBinary binary = do
  running <- lookupEnv "ISLAND_BUNDLE" >>= maybe getExecutablePath pure
  when (running /= binary) do
    createDirectoryIfMissing True (takeDirectory binary)
    copyFile running (binary <> ".new")
    setFileMode (binary <> ".new") 0o755
    renameFile (binary <> ".new") binary

installUnit :: Placement -> Unit -> Lazy.ByteString -> IO ()
installUnit placement unit config = do
  root <- getEffectiveUserID
  when (root /= 0) (failWith NotRoot)
  createDirectoryIfMissing True (takeDirectory unit.config)
  Lazy.writeFile unit.config config
  setFileMode unit.config 0o600
  placeBinary unit.binary
  for_ unit.stateDirectories \directory -> do
    createDirectoryIfMissing True ("/var/lib" </> T.unpack directory)
    setFileMode ("/var/lib" </> T.unpack directory) 0o700
  traverse_ (`setFileMode` 0o755) unit.sharedDirectories
  chmod <- findExecutable "chmod"
  let directory = if placement == Runtime then "/run/systemd/system" else "/etc/systemd/system"
      path = directory </> T.unpack unit.name <> ".service"
  TIO.writeFile path (renderUnit chmod unit)
  setFileMode path 0o644
  runTool "systemctl" ["daemon-reload"]
  runTool "systemctl" (["enable"] <> ["--runtime" | placement == Runtime] <> [unit.name <> ".service"])
  runTool "systemctl" ["restart", unit.name <> ".service"]
