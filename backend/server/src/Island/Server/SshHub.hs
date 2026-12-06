module Island.Server.SshHub
  ( fleetOf
  , certifyWith
  , revokedWith
  ) where

import Control.Concurrent.STM (readTVarIO)
import Control.Monad (when)
import Data.List (nubBy)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Island.Core.Roster (Admitted (..))
import Island.Core.Ssh (Certificate (..), Fleet (..), Holder (..), Kind (..), hostsOf, identify, parsePublicKey, renderPublicKey)
import Island.Server.Caller (addressOf, privileged)
import Island.Server.Config (Agent (..), Machine (..))
import Island.Server.Env (Clock (..), Journal (..), systemClock)
import Island.Server.Hub (Hub (..))
import Island.Server.SshAuthority (Request (..), authorityKey, issue, revocationList)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

fleetOf :: Hub -> IO Fleet
fleetOf hub = do
  admitted <- readTVarIO hub.members
  let configured = [(machine.address, machine.publicKey, name) | machine <- hub.config.edge : hub.config.machines, Just name <- [machine.name]]
      own = [(hub.config.hubAddress, hub.own, name) | Just name <- [hub.config.name]]
  pure
    Fleet
      { domain = hub.config.domain
      , machines = nubBy (\one other -> one.address == other.address) [Holder{key, name, address, machine = True} | (address, key, name) <- own <> configured]
      , members = [Holder{key = member.publicKey, name = member.name, address = member.address, machine = False} | member <- admitted]
      }

refused :: IO a
refused = Rpc.throwRpc Rpc.PermissionDenied "the hub does not certify this"

certifyWith :: Hub -> Rpc.Context -> Wire.CertifyRequest -> IO Wire.CertifyResponse
certifyWith hub context request = do
  fleet <- fleetOf hub
  holder <- maybe refused pure (addressOf context >>= identify fleet)
  when (holder.machine && not (privileged context)) refused
  kind <- case request ^. #kind of
    Wire.CERTIFICATE_KIND_USER -> pure User
    Wire.CERTIFICATE_KIND_HOST -> pure Host
    _ -> refused
  raw <- either (const refused) pure (parsePublicKey (request ^. #publicKey))
  now <- systemClock.now
  issued <- issue hub.authority fleet Request{holder, kind, key = raw} (fromIntegral now)
  authority <- authorityKey hub.authority
  case (issued, authority) of
    (Right (text, certificate), Right ca) ->
      pure
        ( defMessage
            & #certificate .~ text
            & #authority .~ renderPublicKey ca
            & #hosts .~ hostsOf fleet
            & #validAfter .~ certificate.validAfter
            & #validBefore .~ certificate.validBefore
        )
    (Left problem, _) -> hub.journal.write ("an SSH certificate for " <> holder.name <> " was not issued: " <> problem) >> refused
    (_, Left problem) -> hub.journal.write ("the SSH certificate authority is not readable: " <> problem) >> refused

revokedWith :: Hub -> Rpc.Context -> Wire.RevokedRequest -> IO Wire.RevokedResponse
revokedWith hub context _ = do
  fleet <- fleetOf hub
  _ <- maybe refused pure (addressOf context >>= identify fleet)
  now <- systemClock.now
  listed <- revocationList hub.authority fleet (fromIntegral now)
  authority <- authorityKey hub.authority
  case (listed, authority) of
    (Right krl, Right ca) -> pure (defMessage & #krl .~ krl & #authority .~ renderPublicKey ca & #hosts .~ hostsOf fleet)
    (Left problem, _) -> hub.journal.write ("the SSH revocation list was not made: " <> problem) >> refused
    (_, Left problem) -> hub.journal.write ("the SSH certificate authority is not readable: " <> problem) >> refused
