module Island.Server.Cli.Certificates
  ( certificatesParser
  , keepNamed
  , Keeping
  ) where

import Island.Server.NameMachine (Keeping (..), keepNamed)
import Options.Applicative

certificatesParser :: Parser Keeping
certificatesParser =
  hsubparser
    (command "run" (info keeping (progDesc "Keep a TLS key and a publicly trusted certificate for each of this machine's names, <name>.key and <name>.crt, for the proxy that serves them; the hub has them certified")))
 where
  keeping =
    Keeping
      <$> strOption (long "hub" <> help "The hub's island address")
      <*> option auto (long "port" <> value 740 <> help "The hub's port for Hub")
      <*> strOption (long "state" <> value "/var/lib/island-certificates" <> help "Where the keys and certificates are kept")
      <*> strOption (long "group" <> value "root" <> help "The proxy's group, which alone reads them beside root")
      <*> some (strOption (long "name" <> help "A name the hub gives this machine's address, whole: its own or a service's, such as notes.home.example"))
