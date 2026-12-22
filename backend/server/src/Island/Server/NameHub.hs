module Island.Server.NameHub
  ( certifyNameWith
  , certifyWith
  , revokedWith
  ) where

import Control.Concurrent.Async (async, wait)
import Control.Concurrent.STM (atomically, check, modifyTVar', readTVar, writeTVar)
import Control.Exception (IOException, bracket_, try)
import Control.Monad (filterM, unless, when)
import Data.ByteString qualified as ByteString
import Data.Either.Extra (eitherToMaybe)
import Data.List (delete, isPrefixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Island.Core.Names (boundTo, renewAt)
import Island.Core.Ssh (Fleet (..), Holder (..))
import Island.Server.Acme (order)
import Island.Server.Caller (addressOf, privileged)
import Island.Server.Config (Acme, Agent (..), Machine (..), Service (..))
import Island.Server.Env (Clock (..), Journal (..), systemClock)
import Island.Server.Hub (Hub (..))
import Island.Server.NameRequest (leafOf, requests)
import Island.Server.Pairs (durably)
import Island.Server.Roster (lockdown)
import Island.Server.SshHub (certifyWith, fleetOf, revokedWith)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire
import System.Directory (createDirectoryIfMissing)
import System.FilePath ((<.>), (</>))

certifyNameWith :: Hub -> Rpc.Context -> Wire.CertifyNameRequest -> IO Wire.CertifyNameResponse
certifyNameWith hub context request = do
  acme <- maybe refused pure hub.config.acme
  caller <- maybe refused pure (addressOf context)
  unless (privileged context) refused
  -- On its own thread, so a caller that hangs up neither ends lego before it has taken its record back nor lets the
  -- next order start beside it; the caller finds the certificate when it asks again.
  chain <- wait =<< async (inTurn hub caller (certified hub acme caller (request ^. #request)))
  pure (defMessage & #chain .~ TE.decodeLatin1 chain)

refused :: IO a
refused = Rpc.throwRpc Rpc.PermissionDenied "the hub does not certify this"

inTurn :: Hub -> T.Text -> IO a -> IO a
inTurn hub caller action =
  bracket_ entering (atomically (modifyTVar' hub.orderers (delete caller))) do
    atomically (readTVar hub.orderers >>= check . ([caller] `isPrefixOf`))
    action
 where
  entering = do
    entered <- atomically do
      waiting <- readTVar hub.orderers
      let free = caller `notElem` waiting
      when free (writeTVar hub.orderers (waiting <> [caller]))
      pure free
    unless entered (Rpc.throwRpc Rpc.Aborted "the hub is already having a name certified for this address")

certified :: Hub -> Acme -> T.Text -> ByteString.ByteString -> IO ByteString.ByteString
certified hub acme caller request = do
  fleet <- fleetOf hub
  -- Without lockdown the members are whoever the edge says, so only the machines the hub's own configuration declares
  -- have names of theirs, whether or not the machine has a name itself.
  let declared = hub.config.hubAddress : fmap (.address) (hub.config.edge : hub.config.machines)
      known = if lockdown hub.trust then fleet else Fleet{domain = fleet.domain, machines = fleet.machines, members = []}
  unless (lockdown hub.trust || caller `elem` declared) refused
  named <- filterM (requests request) (boundTo known [(service.name, service.address) | service <- concat hub.config.services] caller)
  name <- maybe refused pure (listToMaybe named)
  let path = hub.config.state </> "acme" </> "certificates" </> T.unpack name <.> "crt"
  held <- eitherToMaybe <$> try @IOException (ByteString.readFile path)
  validity <- maybe (pure Nothing) (leafOf request name) held
  now <- systemClock.now
  case (held, validity) of
    (Just chain, Just valid) | now < renewAt valid -> pure chain
    _ -> do
      spaced hub now name
      chain <- order acme (hub.config.state </> "acme" </> "accounts") name request >>= either (unissued hub name caller) pure
      issued <- leafOf request name chain >>= maybe (unissued hub name caller "what the authority issued is not for this key and name") pure
      createDirectoryIfMissing True (hub.config.state </> "acme" </> "certificates")
      durably path chain
      hub.journal.write ("a certificate for " <> name <> " was issued to " <> caller <> ", until " <> T.pack (show (snd issued)))
      pure chain

unissued :: Hub -> T.Text -> T.Text -> T.Text -> IO a
unissued hub name caller problem = do
  hub.journal.write ("a certificate for " <> name <> " was not issued to " <> caller <> ": " <> problem)
  Rpc.throwRpc Rpc.Internal "the certificate was not issued; the hub's log says why"

-- | A caller asking with ever new keys, or in vain, stops at its own names' limit before it reaches the account's.
spaced :: Hub -> Integer -> T.Text -> IO ()
spaced hub now name = do
  allowed <- atomically do
    recent <- filter (> now - 3600) . Map.findWithDefault [] name <$> readTVar hub.ordered
    let allowed = length recent < 5
    when allowed (modifyTVar' hub.ordered (Map.insert name (now : recent)))
    pure allowed
  unless allowed (Rpc.throwRpc Rpc.ResourceExhausted "the hub ordered five certificates for this name in the last hour")
