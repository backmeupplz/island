module Island.Server.Locks
  ( fromWireLock
  , wireLockKey
  , lockKeyOf
  ) where

import Data.ByteString.Base64 qualified as Base64
import Data.Either.Extra (eitherToMaybe)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text.Encoding qualified as TE
import Island.Core.Roster (LockKey (..))
import Island.Server.Config (LockKeyConfig (..))
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire

fromWireLock :: Wire.LockKey -> LockKey
fromWireLock key = LockKey{ed25519 = key ^. #ed25519, mlDsa = key ^. #mlDsa, name = key ^. #name, recovery = key ^. #recovery}

wireLockKey :: LockKey -> Wire.LockKey
wireLockKey key = defMessage & #ed25519 .~ key.ed25519 & #mlDsa .~ key.mlDsa & #name .~ key.name & #recovery .~ key.recovery

lockKeyOf :: LockKeyConfig -> Maybe LockKey
lockKeyOf configured = do
  ed25519 <- eitherToMaybe (Base64.decode (TE.encodeUtf8 configured.ed25519))
  mlDsa <- eitherToMaybe (Base64.decode (TE.encodeUtf8 configured.mlDsa))
  pure LockKey{ed25519, mlDsa, name = configured.name, recovery = configured.recovery == Just True}
