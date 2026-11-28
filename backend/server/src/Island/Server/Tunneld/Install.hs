module Island.Server.Tunneld.Install
  ( TunnelUnit (..)
  , tunnelUnit
  , renderTunnelUnit
  , signPolicy
  , installTunneld
  , unitPath
  ) where

import Control.Exception (IOException, throwIO, try)
import Control.Monad (unless, when)
import Data.Foldable (for_)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Island.Server.Install (InstallError (..), Placement (..), hardening, placeBinary, runTool)
import Island.Server.Tunneld.Device (signAction)
import System.Directory (createDirectoryIfMissing)
import System.Environment (lookupEnv)
import System.FilePath (takeDirectory, (</>))
import System.Posix.Files (setFileMode)
import System.Posix.User (getEffectiveUserID, getGroupEntryForName)

data TunnelUnit = TunnelUnit
  { binary :: FilePath
  , group :: T.Text
  , searchPath :: T.Text
  }

tunnelUnit :: FilePath -> TunnelUnit
tunnelUnit binary =
  TunnelUnit
    { binary
    , group = "island"
    , searchPath = "/run/wrappers/bin:/run/current-system/sw/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
    }

renderTunnelUnit :: TunnelUnit -> T.Text
renderTunnelUnit unit =
  T.unlines $
    [ "[Unit]"
    , "Description=The island app's tunnel helper"
    , "Wants=network-online.target"
    , "After=network-online.target"
    , ""
    , "[Service]"
    , "ExecStart=" <> T.pack unit.binary <> " tunneld run --group " <> unit.group
    , "Group=" <> unit.group
    , "Environment=PATH=" <> unit.searchPath
    ]
      <> [key <> "=" <> value | (key, value) <- hardening, key `notElem` ["ProtectProc", "ProcSubset"]]
      <> [ "StateDirectory=island-tunnel"
         , "StateDirectoryMode=0700"
         , "RuntimeDirectory=island"
         , "RuntimeDirectoryMode=0750"
         , "AmbientCapabilities=CAP_NET_ADMIN"
         , "CapabilityBoundingSet=CAP_NET_ADMIN"
         , "Restart=always"
         , "RestartSec=5"
         , ""
         , "[Install]"
         , "WantedBy=multi-user.target"
         ]

signPolicy :: T.Text
signPolicy =
  T.unlines
    [ "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
    , "<!DOCTYPE policyconfig PUBLIC \"-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN\" \"http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd\">"
    , "<policyconfig>"
    , "  <vendor>island</vendor>"
    , "  <action id=\"" <> signAction <> "\">"
    , "    <description>Sign a change to the island with this device's lock key</description>"
    , "    <message>$(reason)</message>"
    , "    <defaults>"
    , "      <allow_any>auth_self</allow_any>"
    , "      <allow_inactive>auth_self</allow_inactive>"
    , "      <allow_active>auth_self</allow_active>"
    , "    </defaults>"
    , "  </action>"
    , "</policyconfig>"
    ]

unitPath :: Placement -> FilePath
unitPath = \case
  Persistent -> "/etc/systemd/system/island-tunnel.service"
  Runtime -> "/run/systemd/system/island-tunnel.service"

installTunneld :: Placement -> FilePath -> IO ()
installTunneld placement binary = do
  root <- getEffectiveUserID
  when (root /= 0) (throwIO NotRoot)
  placeBinary binary
  let unit = tunnelUnit binary
  present <- try @IOException (getGroupEntryForName (T.unpack unit.group))
  either (const (runTool "groupadd" ["--system", unit.group])) (const (pure ())) present
  invoking <- lookupEnv "SUDO_USER"
  for_ invoking \user -> unless (null user || user == "root") do
    runTool "usermod" ["-aG", unit.group, T.pack user]
    TIO.putStrLn (T.pack user <> " is in the group " <> unit.group <> " from the next login")
  let policy = "/usr/share/polkit-1/actions" </> T.unpack signAction <> ".policy"
  createDirectoryIfMissing True (takeDirectory policy)
  TIO.writeFile policy signPolicy
  setFileMode policy 0o644
  let path = unitPath placement
  TIO.writeFile path (renderTunnelUnit unit)
  setFileMode path 0o644
  runTool "systemctl" ["daemon-reload"]
  runTool "systemctl" (["enable"] <> ["--runtime" | placement == Runtime] <> ["island-tunnel.service"])
  runTool "systemctl" ["restart", "island-tunnel.service"]
