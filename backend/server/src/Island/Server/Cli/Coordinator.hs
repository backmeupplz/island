module Island.Server.Cli.Coordinator
  ( main
  ) where

import Control.Monad (unless)
import Data.Aeson (encode)
import Data.Foldable (for_)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Island.Server.Admin (describeNetwork, invite, kemKeygen, locks, offerRecovery, revoke)
import Island.Server.Cli.Options (Pins (..), TunnelFlags, buildMachines, buildTunnel, installing, loaded, lockKeysOf, machineFlags, pinFlags, placementFlag, tunnelFlags)
import Island.Server.Config (Coordinator (..), Enrolment (..), Machine (..), Range (..))
import Island.Server.Install (Placement, Unit (..), installUnit, required)
import Island.Server.Qr (terminalQr)
import Island.Server.Serve (runCoordinator)
import Lens.Family2 ((^.))
import Options.Applicative

data Installing = Installing
  { interface :: T.Text
  , hubAddress :: Maybe T.Text
  , hubKey :: Maybe T.Text
  , edgeAddress :: Maybe T.Text
  , edgeKey :: Maybe T.Text
  , edgeHost :: Maybe T.Text
  , edgePort :: Int
  , machines :: [T.Text]
  , prefix :: Int
  , poolFirst :: Maybe T.Text
  , poolLast :: Maybe T.Text
  , dns :: Maybe T.Text
  , listen :: Int
  , agentListen :: Int
  , hubPresharedKeyFile :: Maybe FilePath
  , enrolmentHost :: T.Text
  , enrolmentPort :: Int
  , plaintext :: Bool
  , pins :: Pins
  , network :: Maybe FilePath
  , tunnel :: TunnelFlags
  , placement :: Placement
  }

data Command
  = Run FilePath
  | Install Installing
  | Invite FilePath Bool (Maybe T.Text)
  | Revoke FilePath T.Text
  | Locks FilePath
  | KemKeygen FilePath
  | OfferRecovery FilePath FilePath
  | Describe FilePath

main :: IO ()
main = execParser (info (commands <**> helper) (progDesc "island-coordinator: tell the island's members where the hub is")) >>= run

commands :: Parser Command
commands =
  hsubparser
    ( command "run" (info (Run <$> strArgument (metavar "CONFIG")) (progDesc "Serve the coordinator on the edge"))
        <> command "install" (info (Install <$> installing') (progDesc "Write the configuration and a hardened systemd unit, then start it"))
        <> command "invite" (info (Invite <$> socket <*> switch (long "pin" <> help "Also accept four digits") <*> optional (strOption (long "address" <> metavar "ADDRESS" <> help "Enrol the invited device at this free address in the pool"))) (progDesc "Open an invitation, from the edge itself"))
        <> command "revoke" (info (Revoke <$> socket <*> strOption (long "public-key")) (progDesc "Remove a device no roster admits, from the edge itself"))
        <> command "locks" (info (Locks <$> socket) (progDesc "List the lock keys devices have offered, with their fingerprints"))
        <> command "kem-keygen" (info (KemKeygen <$> strOption (long "out")) (progDesc "Make the edge's static ML-KEM key for sealed enrolment and print its public half"))
        <> command "network" (info (Describe <$> strOption (long "deployment" <> help "The network descriptor in the app's deployment.json form")) (progDesc "Check a network descriptor and print the digest its invitations carry"))
        <> command "offer-recovery" (info (OfferRecovery <$> socket <*> strOption (long "lock")) (progDesc "Offer a lock key as the recovery key, for two trusted devices to approve"))
    )
 where
  socket = strOption (long "socket" <> value "/run/island/admin.sock" <> help "The coordinator's admin socket")
  maybeText name description = optional (strOption (long name <> help description))
  installing' =
    Installing
      <$> strOption (long "interface" <> value "island")
      <*> maybeText "hub-address" "The hub's island address"
      <*> maybeText "hub-key" "The hub's WireGuard public key"
      <*> maybeText "edge-address" "This machine's island address"
      <*> maybeText "edge-key" "This machine's WireGuard public key"
      <*> maybeText "edge-host" "This machine's public address, where members reach its WireGuard"
      <*> option auto (long "edge-port" <> value 51820)
      <*> machineFlags
      <*> option auto (long "prefix" <> value 24 <> help "The island subnet's prefix length")
      <*> maybeText "pool-first" "The first address given to enrolled members"
      <*> maybeText "pool-last" "The last address given to enrolled members"
      <*> maybeText "dns" "The resolver members use while connected"
      <*> option auto (long "listen" <> value 7400)
      <*> option auto (long "agent-listen" <> value 7401)
      <*> optional (strOption (long "hub-psk-file" <> help "The pre-shared key of the hub's peer"))
      <*> strOption (long "enrolment-host" <> value "0.0.0.0")
      <*> option auto (long "enrolment-port" <> value 7443)
      <*> switch (long "no-tls" <> help "Serve enrolment without TLS")
      <*> pinFlags
      <*> optional (strOption (long "network" <> help "The network descriptor, in the app's deployment.json form, served to devices that join from an invitation"))
      <*> tunnelFlags "/etc/island/coordinator.key"
      <*> placementFlag

run :: Command -> IO ()
run = \case
  Run path -> loaded path runCoordinator
  Invite path pin address -> do
    invitation <- invite path pin address
    TIO.putStrLn ("code " <> invitation ^. #code)
    TIO.putStrLn ("pin " <> invitation ^. #pin)
    unless (T.null (invitation ^. #text)) do
      TIO.putStrLn ("invite " <> invitation ^. #text)
      for_ (terminalQr (invitation ^. #text)) TIO.putStr
  Revoke path key -> revoke path key
  Locks path -> locks path
  KemKeygen directory -> kemKeygen directory
  OfferRecovery path directory -> offerRecovery path directory
  Describe path -> describeNetwork path
  Install flags -> installing (install flags)

install :: Installing -> IO ()
install flags = do
  hubAddress <- required "hub-address" flags.hubAddress
  hubKey <- required "hub-key" flags.hubKey
  edgeAddress <- required "edge-address" flags.edgeAddress
  edgeKey <- required "edge-key" flags.edgeKey
  edgeHost <- required "edge-host" flags.edgeHost
  first <- required "pool-first" flags.poolFirst
  last' <- required "pool-last" flags.poolLast
  dns <- required "dns" flags.dns
  machines <- buildMachines flags.machines
  lockKeys <- lockKeysOf flags.pins
  tunnel <- buildTunnel flags.tunnel
  let secured file = if flags.plaintext then Nothing else Just ("/var/lib/island" <> file)
      config =
        Coordinator
          { interface = flags.interface
          , hub = Machine{address = hubAddress, publicKey = hubKey, name = Nothing}
          , edge = Machine{address = edgeAddress, publicKey = edgeKey, name = Nothing}
          , edgeHost
          , edgePort = flags.edgePort
          , machines
          , prefix = flags.prefix
          , pool = Range{first, last = last'}
          , dns
          , listen = flags.listen
          , enrolment = Enrolment{host = flags.enrolmentHost, port = flags.enrolmentPort, certificate = secured "/enrolment.crt", key = secured "/enrolment.key"}
          , database = "/var/lib/island/members.db"
          , keys = "/run/island"
          , hubKeyFile = flags.hubPresharedKeyFile
          , agentListen = flags.agentListen
          , adminSocket = "/run/island/admin.sock"
          , lockKeys
          , enrolmentKem = "/var/lib/island/enrolment-kem"
          , minRosterVersion = Just flags.pins.minRosterVersion
          , recoveryKey = flags.pins.recoveryKey
          , rosterDigest = flags.pins.rosterDigest
          , tunnel
          , network = flags.network
          , limited = Nothing
          }
  installUnit
    flags.placement
    Unit
      { name = "island-coordinator"
      , description = "The island's coordinator"
      , binary = "/usr/local/bin/island-coordinator"
      , config = "/etc/island/coordinator.json"
      , stateDirectories = ["island"]
      , runtimeDirectory = "island"
      , preserveRuntime = False
      , capabilities = ["CAP_NET_ADMIN"]
      , memoryMax = Nothing
      , sharedDirectories = []
      }
    (encode config)
