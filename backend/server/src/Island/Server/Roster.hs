module Island.Server.Roster
  ( Trust (..)
  , Verified (..)
  , RosterProblem (..)
  , fromWireLock
  , wireLockKey
  , wireRoster
  , decodeSigned
  , verifySigned
  , signRoster
  , countersign
  , approvedKeys
  , lockdown
  , lockKeyOf
  , digestOf
  , checkTrust
  ) where

import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.ByteString.Base64 qualified as Base64
import Data.Either.Extra (eitherToMaybe)
import Data.Maybe (catMaybes)
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Island.Core.Roster (Admitted (..), LockKey (..), Policy (..), Roster (..), RosterError (..), accept, chained, countersigned, fingerprint, rosterDigest, signedBytes, signerOf)
import Island.Server.Config (LockKeyConfig (..))
import Island.Server.Lock (LockPrivate, LockPublic (..), Signature (..), sign, verify)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire

data Trust = Trust
  { policy :: Policy
  , genesis :: [LockKey]
  }

data Verified = Verified
  { roster :: Roster
  , signed :: Wire.SignedRoster
  }

data RosterProblem
  = Undecodable
  | UnknownSigner
  | BadSignature
  | Rejected RosterError
  | Incomplete
  deriving stock (Eq, Show)

lockdown :: Trust -> Bool
lockdown trust = not (null trust.genesis)

fromWireLock :: Wire.LockKey -> LockKey
fromWireLock key = LockKey{ed25519 = key ^. #ed25519, mlDsa = key ^. #mlDsa, name = key ^. #name, recovery = key ^. #recovery}

wireLockKey :: LockKey -> Wire.LockKey
wireLockKey key = defMessage & #ed25519 .~ key.ed25519 & #mlDsa .~ key.mlDsa & #name .~ key.name & #recovery .~ key.recovery

fromWire :: Wire.Roster -> Roster
fromWire roster =
  Roster
    { version = roster ^. #version
    , members = [Admitted{name = member ^. #name, publicKey = member ^. #publicKey, address = member ^. #address, approvedBy = member ^. #approvedBy} | member <- roster ^. #members]
    , lockKeys = fmap fromWireLock (roster ^. #lockKeys)
    , previous = roster ^. #previous
    }

wireRoster :: Roster -> Wire.Roster
wireRoster roster =
  defMessage
    & #version .~ roster.version
    & #members .~ [defMessage & #name .~ member.name & #publicKey .~ member.publicKey & #address .~ member.address & #approvedBy .~ member.approvedBy | member <- roster.members]
    & #lockKeys .~ fmap wireLockKey roster.lockKeys
    & #previous .~ roster.previous

decodeSigned :: Wire.SignedRoster -> Maybe Verified
decodeSigned signed = either (const Nothing) (\roster -> Just Verified{roster = fromWire roster, signed}) (decodeMessage (signed ^. #roster))

verifySigned :: Trust -> Maybe Verified -> Wire.SignedRoster -> IO (Either RosterProblem Verified)
verifySigned trust current signed = case decodeMessage (signed ^. #roster) of
  Left _ -> pure (Left Undecodable)
  Right wire -> do
    let trusted = maybe trust.genesis (.roster.lockKeys) current
        primary = (signed ^. #signer, Signature{ed25519 = signed ^. #ed25519Signature, mlDsa = signed ^. #mlDsaSignature})
        extras = [(extra ^. #signer, Signature{ed25519 = extra ^. #ed25519Signature, mlDsa = extra ^. #mlDsaSignature}) | extra <- signed ^. #countersignatures]
        check (signer, signature) = case signerOf trusted signer of
          Nothing -> pure Nothing
          Just key -> do
            genuine <- verify LockPublic{ed25519 = key.ed25519, mlDsa = key.mlDsa} (signedBytes (signed ^. #roster)) signature
            pure (if genuine then Just key else Nothing)
        candidate = fromWire wire
        pinned = case (current, trust.policy.pinnedDigest) of
          (Nothing, Just digest) | rosterDigest (signed ^. #roster) /= digest -> Left Unchained
          _ -> Right ()
        judged valid = do
          pinned
          chained (fmap (rosterDigest . (^. #roster) . (.signed)) current) valid candidate
          checked <- accept trust.policy (maybe 0 (.roster.version) current) candidate
          countersigned trusted valid candidate
          pure checked
    if length extras >= length trusted
      then pure (Left (Rejected TooManySignatures))
      else
        check primary >>= \case
          Nothing -> pure (Left (maybe UnknownSigner (const BadSignature) (signerOf trusted (fst primary))))
          Just first -> do
            others <- catMaybes <$> traverse check extras
            pure case judged (first : others) of
              Left NeedsSecondSignature -> Left Incomplete
              Left problem -> Left (Rejected problem)
              Right roster -> Right Verified{roster, signed}

signRoster :: LockPublic -> LockPrivate -> Roster -> IO (Maybe Wire.SignedRoster)
signRoster public private roster = do
  let bytes = encodeMessage (wireRoster roster)
      signer = fingerprint LockKey{ed25519 = public.ed25519, mlDsa = public.mlDsa, name = "", recovery = False}
  signature <- sign private (signedBytes bytes)
  pure (fmap (\made -> defMessage & #roster .~ bytes & #signer .~ signer & #ed25519Signature .~ made.ed25519 & #mlDsaSignature .~ made.mlDsa) signature)

countersign :: LockPublic -> LockPrivate -> Wire.SignedRoster -> IO (Maybe Wire.SignedRoster)
countersign public private signed = do
  let signer = fingerprint LockKey{ed25519 = public.ed25519, mlDsa = public.mlDsa, name = "", recovery = False}
  signature <- sign private (signedBytes (signed ^. #roster))
  pure (fmap (\made -> signed & #countersignatures .~ signed ^. #countersignatures <> [defMessage & #signer .~ signer & #ed25519Signature .~ made.ed25519 & #mlDsaSignature .~ made.mlDsa]) signature)

approvedKeys :: Maybe Verified -> Set.Set T.Text
approvedKeys = maybe Set.empty (Set.fromList . fmap (.publicKey) . (.roster.members))

digestOf :: Maybe T.Text -> Maybe ByteString.ByteString
digestOf = (>>= eitherToMaybe . Base16.decode . TE.encodeUtf8)

checkTrust :: [LockKeyConfig] -> Maybe T.Text -> Maybe T.Text -> Either T.Text ()
checkTrust keys recovery digest
  | not (all (any wellFormed . lockKeyOf) keys) = Left "a configured lock key does not decode to Ed25519 and ML-DSA-65 public keys"
  | not (all hash recovery) = Left "the recovery key's fingerprint is not 64 hex digits"
  | not (all hash digest) = Left "the pinned roster digest is not 64 hex digits"
  | otherwise = Right ()
 where
  wellFormed key = ByteString.length key.ed25519 == 32 && ByteString.length key.mlDsa == 1952
  hash = any ((== 32) . ByteString.length) . Base16.decode . TE.encodeUtf8

lockKeyOf :: LockKeyConfig -> Maybe LockKey
lockKeyOf configured = do
  ed25519 <- eitherToMaybe (Base64.decode (TE.encodeUtf8 configured.ed25519))
  mlDsa <- eitherToMaybe (Base64.decode (TE.encodeUtf8 configured.mlDsa))
  pure LockKey{ed25519, mlDsa, name = configured.name, recovery = configured.recovery == Just True}
