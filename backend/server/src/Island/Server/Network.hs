module Island.Server.Network
  ( Network (..)
  , NetworkMachine (..)
  , NetworkError (..)
  , Invite (..)
  , networkVersion
  , encodeNetwork
  , decodeNetwork
  , networkDigest
  , requestToken
  , fromDeployment
  , readDeployment
  , loadNetwork
  , renderInvite
  , parseInvite
  , trustingOf
  , describeNetworkError
  , content
  , following
  , changesBetween
  ) where

import Control.Exception (throwIO)
import Control.Monad (unless, when)
import Crypto.Hash (Digest, SHA256, hash)
import Data.Aeson (FromJSON, eitherDecodeStrict)
import Data.Bifunctor (first)
import Data.ByteArray (convert)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Base64.URL qualified as Base64Url
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, ord)
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (for_)
import Data.Maybe (fromMaybe)
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Read qualified as Read
import Data.Word (Word32, Word64)
import GHC.Generics (Generic, Generically (..))
import Island.Core.Roster (LockKey (..))
import Island.Server.Config (LockKeyConfig (..), Range (..), Trusting (..))
import Island.Server.Lock (LockPublic (..))
import Island.Server.Locks (fromWireLock, lockKeyOf, wireLockKey)
import Lens.Family2 ((&), (.~), (^.))
import Proto.Island.V1.Island qualified as Wire
import Text.Printf (printf)

data NetworkMachine = NetworkMachine
  { name :: T.Text
  , address :: T.Text
  , publicKey :: T.Text
  }
  deriving stock (Eq, Show)

data Network = Network
  { host :: T.Text
  , port :: Word32
  , certificate :: ByteString.ByteString
  , hubKey :: T.Text
  , hubAddress :: T.Text
  , edgeKey :: T.Text
  , edgeAddress :: T.Text
  , edgeName :: T.Text
  , edgePort :: Word32
  , prefix :: Word32
  , coordinatorPort :: Word32
  , edgeKem :: ByteString.ByteString
  , hubSigning :: LockPublic
  , poolFirst :: T.Text
  , poolLast :: T.Text
  , machines :: [NetworkMachine]
  , lockKeys :: [LockKey]
  , minRosterVersion :: Word64
  , deliverPort :: Word32
  , rosterDigest :: ByteString.ByteString
  , previous :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data NetworkError
  = Unreadable T.Text
  | Undecodable T.Text
  | WrongLength T.Text
  | UnknownVersion Word32
  | NotCanonical
  | NotAnInvite
  deriving stock (Eq, Show)

data Invite = Invite
  { code :: T.Text
  , host :: T.Text
  , port :: Word32
  , digest :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

networkVersion :: Word32
networkVersion = 1

describeNetworkError :: NetworkError -> T.Text
describeNetworkError = \case
  Unreadable reason -> "the network descriptor could not be read: " <> reason
  Undecodable field -> "the network descriptor's " <> field <> " does not decode"
  WrongLength field -> "the network descriptor's " <> field <> " has the wrong length"
  UnknownVersion version -> "the network descriptor's version " <> T.pack (show version) <> " is not known"
  NotCanonical -> "the network descriptor is not in its canonical form"
  NotAnInvite -> "that is not an island invitation"

encodeNetwork :: Network -> ByteString.ByteString
encodeNetwork network =
  encodeMessage
    ( defMessage
        & #version .~ networkVersion
        & #host .~ network.host
        & #port .~ network.port
        & #certificate .~ network.certificate
        & #hubKey .~ network.hubKey
        & #hubAddress .~ network.hubAddress
        & #edgeKey .~ network.edgeKey
        & #edgeAddress .~ network.edgeAddress
        & #edgeName .~ network.edgeName
        & #edgePort .~ network.edgePort
        & #prefix .~ network.prefix
        & #coordinatorPort .~ network.coordinatorPort
        & #edgeKem .~ network.edgeKem
        & #hubEd25519 .~ network.hubSigning.ed25519
        & #hubMlDsa .~ network.hubSigning.mlDsa
        & #poolFirst .~ network.poolFirst
        & #poolLast .~ network.poolLast
        & #machines .~ fmap wireMachine network.machines
        & #lockKeys .~ fmap wireLockKey network.lockKeys
        & #minRosterVersion .~ network.minRosterVersion
        & #deliverPort .~ network.deliverPort
        & #rosterDigest .~ network.rosterDigest
        & #previous .~ network.previous
        :: Wire.Network
    )
 where
  wireMachine machine = defMessage & #name .~ machine.name & #address .~ machine.address & #publicKey .~ machine.publicKey

decodeNetwork :: ByteString.ByteString -> Either NetworkError Network
decodeNetwork bytes = do
  wire :: Wire.Network <- first (const (Undecodable "serialisation")) (decodeMessage bytes)
  unless (wire ^. #version == networkVersion) (Left (UnknownVersion (wire ^. #version)))
  let network =
        Network
          { host = wire ^. #host
          , port = wire ^. #port
          , certificate = wire ^. #certificate
          , hubKey = wire ^. #hubKey
          , hubAddress = wire ^. #hubAddress
          , edgeKey = wire ^. #edgeKey
          , edgeAddress = wire ^. #edgeAddress
          , edgeName = wire ^. #edgeName
          , edgePort = wire ^. #edgePort
          , prefix = wire ^. #prefix
          , coordinatorPort = wire ^. #coordinatorPort
          , edgeKem = wire ^. #edgeKem
          , hubSigning = LockPublic{ed25519 = wire ^. #hubEd25519, mlDsa = wire ^. #hubMlDsa}
          , poolFirst = wire ^. #poolFirst
          , poolLast = wire ^. #poolLast
          , machines = [NetworkMachine{name = machine ^. #name, address = machine ^. #address, publicKey = machine ^. #publicKey} | machine <- wire ^. #machines]
          , lockKeys = fmap fromWireLock (wire ^. #lockKeys)
          , minRosterVersion = wire ^. #minRosterVersion
          , deliverPort = wire ^. #deliverPort
          , rosterDigest = wire ^. #rosterDigest
          , previous = wire ^. #previous
          }
  unless (encodeNetwork network == bytes) (Left NotCanonical)
  checked network

checked :: Network -> Either NetworkError Network
checked network = do
  sized "edgeKem" 1184 network.edgeKem
  sized "hubSigning.ed25519" 32 network.hubSigning.ed25519
  sized "hubSigning.mlDsa" 1952 network.hubSigning.mlDsa
  for_ network.lockKeys \key -> sized "lockKeys.ed25519" 32 key.ed25519 >> sized "lockKeys.mlDsa" 1952 key.mlDsa
  unless (ByteString.null network.rosterDigest) (sized "rosterDigest" 32 network.rosterDigest)
  unless (ByteString.null network.previous) (sized "previous" 32 network.previous)
  pure network
 where
  sized field size bytes = when (ByteString.length bytes /= size) (Left (WrongLength field))

networkDigest :: ByteString.ByteString -> ByteString.ByteString
networkDigest bytes = convert (hash ("island/v1 network\0" <> bytes) :: Digest SHA256)

requestToken :: T.Text -> ByteString.ByteString
requestToken code = convert (hash ("island/v1 network request\0" <> TE.encodeUtf8 code) :: Digest SHA256)

data Signing = Signing
  { ed25519 :: T.Text
  , mlDsa :: T.Text
  }
  deriving stock (Generic)
  deriving (FromJSON) via Generically Signing

data Machine = Machine
  { name :: Maybe T.Text
  , address :: T.Text
  , publicKey :: T.Text
  }
  deriving stock (Generic)
  deriving (FromJSON) via Generically Machine

data Deployment = Deployment
  { host :: T.Text
  , port :: Word32
  , certificate :: T.Text
  , hubKey :: T.Text
  , hubAddress :: T.Text
  , edgeKey :: T.Text
  , edgeAddress :: T.Text
  , edgeName :: Maybe T.Text
  , edgePort :: Word32
  , prefix :: Word32
  , coordinatorPort :: Word32
  , edgeKem :: T.Text
  , hubSigning :: Signing
  , poolFirst :: T.Text
  , poolLast :: T.Text
  , machines :: Maybe [Machine]
  , lockKeys :: Maybe [LockKeyConfig]
  , minRosterVersion :: Maybe Word64
  , deliverPort :: Maybe Word32
  , rosterDigest :: Maybe T.Text
  , previous :: Maybe T.Text
  }
  deriving stock (Generic)
  deriving (FromJSON) via Generically Deployment

fromDeployment :: ByteString.ByteString -> Either NetworkError Network
fromDeployment json = do
  deployment :: Deployment <- first (Unreadable . T.pack) (eitherDecodeStrict json)
  certificate <- decoded "certificate" (Base64.decode (pemBody deployment.certificate))
  edgeKem <- decoded "edgeKem" (base64 deployment.edgeKem)
  ed25519 <- decoded "hubSigning.ed25519" (base64 deployment.hubSigning.ed25519)
  mlDsa <- decoded "hubSigning.mlDsa" (base64 deployment.hubSigning.mlDsa)
  lockKeys <- traverse (maybe (Left (Undecodable "lockKeys")) Right . lockKeyOf) (fromMaybe [] deployment.lockKeys)
  rosterDigest <- decoded "rosterDigest" (Base16.decode (TE.encodeUtf8 (fromMaybe "" deployment.rosterDigest)))
  previous <- decoded "previous" (Base16.decode (TE.encodeUtf8 (fromMaybe "" deployment.previous)))
  checked
    Network
      { host = deployment.host
      , port = deployment.port
      , certificate
      , hubKey = deployment.hubKey
      , hubAddress = deployment.hubAddress
      , edgeKey = deployment.edgeKey
      , edgeAddress = deployment.edgeAddress
      , edgeName = fromMaybe "" deployment.edgeName
      , edgePort = deployment.edgePort
      , prefix = deployment.prefix
      , coordinatorPort = deployment.coordinatorPort
      , edgeKem
      , hubSigning = LockPublic{ed25519, mlDsa}
      , poolFirst = deployment.poolFirst
      , poolLast = deployment.poolLast
      , machines = [NetworkMachine{name = fromMaybe "" machine.name, address = machine.address, publicKey = machine.publicKey} | machine <- fromMaybe [] deployment.machines]
      , lockKeys
      , minRosterVersion = sum deployment.minRosterVersion
      , deliverPort = fromMaybe 740 deployment.deliverPort
      , rosterDigest
      , previous
      }
 where
  base64 = Base64.decode . TE.encodeUtf8
  decoded field = first (const (Undecodable field))
  pemBody pem = TE.encodeUtf8 (T.concat [T.strip line | line <- T.lines pem, not ("-----" `T.isPrefixOf` T.strip line)])

readDeployment :: FilePath -> IO (Either NetworkError Network)
readDeployment path = fromDeployment <$> ByteString.readFile path

loadNetwork :: FilePath -> IO Network
loadNetwork path = do
  bytes <- ByteString.readFile path
  either (throwIO . userError . T.unpack . describeNetworkError) pure (either (const (fromDeployment bytes)) Right (decodeNetwork bytes))

trustingOf :: Network -> Trusting
trustingOf network =
  Trusting
    { lockKeys = [LockKeyConfig{name = key.name, ed25519 = encoded key.ed25519, mlDsa = encoded key.mlDsa, recovery = Just key.recovery} | key <- network.lockKeys]
    , recoveryKey = Nothing
    , minRosterVersion = Just network.minRosterVersion
    , pool = Range{first = network.poolFirst, last = network.poolLast}
    , reservedKeys = network.hubKey : network.edgeKey : fmap (.publicKey) network.machines
    , reservedAddresses = network.hubAddress : network.edgeAddress : fmap (.address) network.machines
    , hubAddress = network.hubAddress
    , deliverPort = fromIntegral network.deliverPort
    , rosterDigest = if ByteString.null network.rosterDigest then Nothing else Just (TE.decodeUtf8 (Base16.encode network.rosterDigest))
    }
 where
  encoded = TE.decodeUtf8 . Base64.encode

content :: Network -> Network
content Network{..} = Network{previous = mempty, ..}

following :: ByteString.ByteString -> Network -> ByteString.ByteString
following before Network{..} = encodeNetwork Network{previous = networkDigest before, ..}

changesBetween :: Network -> Network -> [T.Text]
changesBetween before after =
  [ "Adds machine " <> named machine <> " · " <> machine.address
  | machine <- after.machines
  , machine.publicKey `notElem` fmap (.publicKey) before.machines
  ]
    <> [ "Removes machine " <> named machine <> " · " <> machine.address
       | machine <- before.machines
       , machine.publicKey `notElem` fmap (.publicKey) after.machines
       ]
    <> [ "Changes machine " <> named old <> " to " <> named new <> " · " <> new.address
       | old <- before.machines
       , new <- after.machines
       , old.publicKey == new.publicKey
       , old /= new
       ]
    <> [line | (True, line) <- edits]
 where
  named machine = if T.null machine.name then "without a name" else machine.name
  edits =
    [ (before.host /= after.host || before.port /= after.port, "Moves the edge's enrolment to " <> after.host <> ":" <> shown after.port)
    , (before.certificate /= after.certificate, "Replaces the edge's certificate")
    , (before.edgeKem /= after.edgeKem, "Replaces the edge's enrolment key")
    , (before.edgeKey /= after.edgeKey, "Replaces the edge's WireGuard key")
    , (before.edgeAddress /= after.edgeAddress, "Moves the edge to " <> after.edgeAddress <> " on the island")
    , (before.edgePort /= after.edgePort, "Moves the edge's WireGuard port to " <> shown after.edgePort)
    , (before.edgeName /= after.edgeName, "Renames the edge to " <> after.edgeName)
    , (before.coordinatorPort /= after.coordinatorPort, "Moves the coordinator to port " <> shown after.coordinatorPort)
    , (before.hubKey /= after.hubKey, "Replaces home's WireGuard key")
    , (before.hubAddress /= after.hubAddress, "Moves home to " <> after.hubAddress <> " on the island")
    , (before.hubSigning /= after.hubSigning, "Replaces home's directory key")
    , (before.deliverPort /= after.deliverPort, "Moves home's service to port " <> shown after.deliverPort)
    , (before.prefix /= after.prefix, "Changes the island's subnet to /" <> shown after.prefix)
    , (before.poolFirst /= after.poolFirst || before.poolLast /= after.poolLast, "Gives new devices addresses from " <> after.poolFirst <> " to " <> after.poolLast)
    , (before.lockKeys /= after.lockKeys, "Changes the lock keys a new device trusts before its first roster")
    , (before.minRosterVersion /= after.minRosterVersion || before.rosterDigest /= after.rosterDigest, "Changes the roster a new device starts from")
    ]
  shown = T.pack . show

renderInvite :: Invite -> T.Text
renderInvite invite =
  "island:enrol?code="
    <> escaped invite.code
    <> "&edge="
    <> escaped (bracketed invite.host <> ":" <> T.pack (show invite.port))
    <> "&network="
    <> TE.decodeUtf8 (Base64Url.encodeUnpadded invite.digest)
 where
  bracketed host = if T.any (== ':') host then "[" <> host <> "]" else host

parseInvite :: T.Text -> Either NetworkError Invite
parseInvite text = do
  query <- maybe (Left NotAnInvite) Right (T.stripPrefix "island:enrol?" (T.strip text))
  let fields = [(key, value) | part <- T.splitOn "&" query, let (key, rest) = T.breakOn "=" part, Just value <- [unescaped =<< T.stripPrefix "=" rest]]
      field key = maybe (Left NotAnInvite) Right (lookup key fields)
  code <- field "code"
  (host, port) <- maybe (Left NotAnInvite) Right . endpoint =<< field "edge"
  digest <- first (const NotAnInvite) . Base64Url.decodeUnpadded . TE.encodeUtf8 =<< field "network"
  when (T.null code || ByteString.length digest /= 32) (Left NotAnInvite)
  pure Invite{code, host, port, digest}
 where
  endpoint value = do
    (host, rest) <- case T.stripPrefix "[" value of
      Just bracketed -> let (inner, after) = T.breakOn "]" bracketed in (inner,) <$> T.stripPrefix "]" after
      Nothing -> let (before, after) = T.breakOnEnd ":" value in (,":" <> after) <$> T.stripSuffix ":" before
    digits <- T.stripPrefix ":" rest
    case Read.decimal digits of
      Right (port, "") | not (T.null host), port > 0, port < (65536 :: Integer) -> Just (host, fromIntegral port)
      _ -> Nothing

escaped :: T.Text -> T.Text
escaped = T.concatMap \character ->
  if isAsciiLower character || isAsciiUpper character || isDigit character || T.elem character "-._~"
    then T.singleton character
    else T.concat [T.pack (printf "%%%02X" byte) | byte <- ByteString.unpack (TE.encodeUtf8 (T.singleton character))]

unescaped :: T.Text -> Maybe T.Text
unescaped value = eitherToMaybe . TE.decodeUtf8' . ByteString.pack =<< go (T.unpack value)
 where
  go = \case
    [] -> Just []
    '%' : high : low : rest -> (:) <$> hexByte high low <*> go rest
    '%' : _ -> Nothing
    '+' : rest -> (fromIntegral (ord ' ') :) <$> go rest
    character : rest
      | ord character < 128 -> (fromIntegral (ord character) :) <$> go rest
      | otherwise -> (ByteString.unpack (TE.encodeUtf8 (T.singleton character)) <>) <$> go rest
  hexByte high low = case Base16.decode (TE.encodeUtf8 (T.pack [high, low])) of
    Right byte | [single] <- ByteString.unpack byte -> Just single
    _ -> Nothing
