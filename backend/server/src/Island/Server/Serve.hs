module Island.Server.Serve
  ( runCoordinator
  , limited
  , stopSignal
  , running
  ) where

import Control.Concurrent (threadDelay)
import Control.Concurrent.Async (mapConcurrently_, race_)
import Control.Concurrent.MVar (MVar, newEmptyMVar, readMVar, tryPutMVar)
import Control.Exception (IOException, try)
import Control.Monad (forever, void, when, (<=<), (>=>))
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (for_)
import Data.ProtoLens (decodeMessage)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Island.Server.Admin (makeKem)
import Island.Server.Certificate (ensureCertificate)
import Island.Server.Config (Coordinator (..), Enrolment (..), Machine (..))
import Island.Server.Coordinator (Capabilities (..), enrolment, island, newEdge, reconcileEdge, watchSightings)
import Island.Server.Edge (healMembers)
import Island.Server.Env (Journal (..), stderrJournal, systemClock)
import Island.Server.Kem (decapsulationFrom)
import Island.Server.Kernel (netlinkWg)
import Island.Server.Network (Network (..), describeNetworkError, encodeNetwork, networkDigest, readDeployment)
import Island.Server.Random (systemRandom)
import Island.Server.Roster (checkTrust, decodeSigned)
import Island.Server.Store (Store (..), openStore)
import Island.Server.Tunnel (bringUp, describeTunnelError, routeSubnet)
import Peculiar.Rpc qualified as Rpc
import System.Directory (doesFileExist)
import System.Exit (exitFailure)
import System.FilePath ((</>))
import System.Posix.Signals (Handler (..), installHandler, sigINT, sigTERM)

stopSignal :: IO (MVar ())
stopSignal = do
  stop <- newEmptyMVar
  for_ [sigTERM, sigINT] \signal -> installHandler signal (CatchOnce (void (tryPutMVar stop ()))) Nothing
  pure stop

running :: MVar () -> [IO ()] -> [IO ()] -> IO ()
running stop servers loops = mapConcurrently_ id (race_ (readMVar stop) (mapConcurrently_ id loops) : servers)

limited :: MVar () -> Rpc.Settings -> Rpc.Settings
limited stop settings =
  settings
    { Rpc.stopWhen = readMVar stop
    , Rpc.grace = Rpc.seconds 5
    , Rpc.calls = Rpc.defaultCalls{Rpc.receiveLimit = Just 262144, Rpc.headerLimit = Just 16384, Rpc.revealErrors = False}
    , Rpc.maxConnections = Just 256
    , Rpc.idleTimeout = Just (Rpc.seconds 300)
    }

readKey :: FilePath -> IO (Maybe T.Text)
readKey path = either (const Nothing) (Just . T.strip) <$> try @IOException (TIO.readFile path)

runCoordinator :: Coordinator -> IO ()
runCoordinator config = do
  either (\problem -> stderrJournal.write problem >> exitFailure) pure (checkTrust config.lockKeys config.recoveryKey config.rosterDigest)
  let failing problem = stderrJournal.write problem >> exitFailure
  for_ config.tunnel (bringUp config.interface >=> either (failing . describeTunnelError) pure)
  routeSubnet config.interface config.hub.address config.prefix >>= either (failing . describeTunnelError) pure
  makeKem config.enrolmentKem
  for_ config.network \path ->
    doesFileExist path >>= \case
      False -> stderrJournal.write ("no network descriptor at " <> T.pack path <> " yet, so invitations name none")
      True ->
        readDeployment path >>= \case
          Left problem -> failing (describeNetworkError problem)
          Right network -> do
            own <- ByteString.readFile (config.enrolmentKem </> "kem.pub")
            when (network.edgeKem /= own || network.hubKey /= config.hub.publicKey || network.edgeKey /= config.edge.publicKey) (failing "the network descriptor names other keys than this edge holds")
            stderrJournal.write ("the network descriptor's digest is " <> TE.decodeUtf8 (Base16.encode (networkDigest (encodeNetwork network))))
  for_ ((,) <$> config.enrolment.certificate <*> config.enrolment.key) \(certificate, key) ->
    ensureCertificate certificate key >>= either (failing . ("the enrolment certificate could not be made: " <>) . T.pack . show) (stderrJournal.write . ("the enrolment certificate's SHA-256 is " <>))
  stop <- stopSignal
  store <- openStore config.database
  hubBase <- maybe (pure Nothing) readKey config.hubKeyFile
  current <- (>>= (decodeSigned <=< eitherToMaybe . decodeMessage)) <$> store.latestRoster
  kem <- maybe (stderrJournal.write "the enrolment ML-KEM key is missing" >> exitFailure) pure . (decapsulationFrom <=< eitherToMaybe) =<< try @IOException (ByteString.readFile (config.enrolmentKem </> "kem.key"))
  edge <- newEdge config Capabilities{clock = systemClock, journal = stderrJournal, wg = netlinkWg, store, random = systemRandom, hubBase, current, kem}
  tls <- case (config.enrolment.certificate, config.enrolment.key) of
    (Just certificate, Just key) -> Rpc.tlsFromFiles certificate key >>= either (\reason -> stderrJournal.write ("tls: " <> T.pack (show reason)) >> exitFailure) (pure . Just)
    _ -> pure Nothing
  let serving host port tlsSettings =
        Rpc.serveEndpoints (limited stop Rpc.defaultSettings{Rpc.host = host, Rpc.port = port, Rpc.tls = tlsSettings})
      adminSocket = Rpc.serveEndpoints (limited stop Rpc.defaultSettings{Rpc.unixSocket = Just config.adminSocket})
  reconcileEdge edge
  running
    stop
    [ serving config.edge.address config.listen tls [Rpc.endpoint (island edge)]
    , serving config.edge.address config.agentListen Nothing [Rpc.endpoint (island edge)]
    , adminSocket [Rpc.endpoint (island edge)]
    , serving config.enrolment.host config.enrolment.port tls [Rpc.endpoint (enrolment edge)]
    ]
    [ watchSightings edge
    , forever (threadDelay 30_000_000 >> reconcileEdge edge >> healMembers edge)
    ]
