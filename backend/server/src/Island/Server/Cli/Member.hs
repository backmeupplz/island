module Island.Server.Cli.Member
  ( main
  ) where

import Data.Aeson (encode)
import Data.ByteString.Lazy.Char8 qualified as Lazy
import Data.Text qualified as T
import Island.Server.Admin (lockKeygen)
import Island.Server.Cli.Tunneld (Tunneld, runTunneldCommand, tunneldParser)
import Island.Server.Env (stderrJournal)
import Island.Server.Join (Joining (..), join)
import Island.Server.Member (Following (..), follow)
import Island.Server.Offline (Change (..), Offline (..), offline, signerOption)
import Options.Applicative

data Command
  = Join Joining
  | Follow Following
  | Signing Offline
  | LockKeygen FilePath T.Text
  | Helper Tunneld

main :: IO ()
main = execParser (info (commands <**> helper) (progDesc "island: join the island, follow its hub, sign its roster, and serve the desktop app")) >>= run

commands :: Parser Command
commands =
  hsubparser
    ( command "join" (info joining (progDesc "Enrol this machine and print its membership as JSON"))
        <> command "follow" (info following (progDesc "Move the hub peer to wherever the coordinator says it is"))
        <> command "roster" (info (Signing <$> signing) (progDesc "Read the roster from the hub, verified from the pinned lock keys, and sign a change to it offline"))
        <> command "lock-keygen" (info (LockKeygen <$> strOption (long "out") <*> strOption (long "name")) (progDesc "Make a lock key in a directory and print its fingerprint"))
        <> command "tunneld" (info (Helper <$> tunneldParser) (progDesc "The desktop app's root helper: its tunnel, keys and lock key"))
    )
 where
  joining =
    fmap Join $
      Joining
        <$> strOption (long "host")
        <*> option auto (long "port")
        <*> strOption (long "edge-kem")
        <*> (Left <$> strOption (long "code") <|> Right <$> strOption (long "pin"))
        <*> strOption (long "name")
        <*> strOption (long "public-key")
  signing =
    Offline
      <$> strOption (long "trust" <> help "The trust file: pinned lock keys, recovery key, floor, pool, reserved keys and addresses, the hub's address")
      <*> signerOption
      <*> hsubparser
        ( command "show" (info (pure Show) (progDesc "Show the verified roster"))
            <> command "approve" (info (Approve <$> strOption (long "public-key") <*> strOption (long "name") <*> strOption (long "address")) (progDesc "Admit a device"))
            <> command "remove" (info (Remove <$> strOption (long "public-key")) (progDesc "Remove a member"))
            <> command "trust-lock" (info (TrustLock <$> strOption (long "key") <*> switch (long "recovery")) (progDesc "Trust a lock key from its directory of public halves"))
            <> command "untrust-lock" (info (UntrustLock <$> strOption (long "fingerprint")) (progDesc "Stop trusting a lock key"))
        )
  following =
    fmap Follow $
      Following
        <$> strOption (long "host")
        <*> option auto (long "port")
        <*> strOption (long "interface")
        <*> strOption (long "hub-key")
        <*> strOption (long "edge-key")
        <*> strOption (long "edge-base")
        <*> strOption (long "hub-signing")
        <*> strOption (long "trust")
        <*> option auto (long "rotate-every" <> value 120)

run :: Command -> IO ()
run = \case
  Join joining -> join joining >>= Lazy.putStrLn . encode
  Follow following -> follow stderrJournal following
  Signing request -> offline request
  LockKeygen directory name -> lockKeygen directory name
  Helper daemon -> runTunneldCommand daemon
