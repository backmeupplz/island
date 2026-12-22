{-# OPTIONS_GHC -O0 #-}

module Island.Server.Config
  ( Machine (..)
  , Range (..)
  , LockKeyConfig (..)
  , Enrolment (..)
  , Coordinator (..)
  , Agent (..)
  , AgentDrain (..)
  , Service (..)
  , Exit (..)
  , Trusting (..)
  , Tunnel (..)
  , TunnelPeer (..)
  , readConfig
  , carriedExit
  , checkExits
  ) where

import Control.Applicative ((<|>))
import Control.Monad (when)
import Data.Aeson (FromJSON, ToJSON, eitherDecodeFileStrict)
import Data.Either.Extra (mapLeft)
import Data.Foldable (find, fold, for_)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing, listToMaybe)
import Data.Text qualified as T
import Data.Word (Word64)
import GHC.Generics (Generic, Generically (..))
import Island.Core.Address (parseAddress)

data Machine = Machine
  { address :: T.Text
  , publicKey :: T.Text
  , name :: Maybe T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Machine

data LockKeyConfig = LockKeyConfig
  { name :: T.Text
  , ed25519 :: T.Text
  , mlDsa :: T.Text
  , recovery :: Maybe Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically LockKeyConfig

data Range = Range
  { first :: T.Text
  , last :: T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Range

data Enrolment = Enrolment
  { host :: T.Text
  , port :: Int
  , certificate :: Maybe FilePath
  , key :: Maybe FilePath
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Enrolment

data TunnelPeer = TunnelPeer
  { publicKey :: T.Text
  , allowedIps :: [T.Text]
  , endpoint :: Maybe T.Text
  , presharedKeyFile :: Maybe FilePath
  , persistentKeepalive :: Maybe Int
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically TunnelPeer

data Tunnel = Tunnel
  { privateKeyFile :: FilePath
  , listenPort :: Int
  , address :: T.Text
  , prefix :: Int
  , peers :: [TunnelPeer]
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Tunnel

data Coordinator = Coordinator
  { interface :: T.Text
  , hub :: Machine
  , edge :: Machine
  , edgeHost :: T.Text
  , edgePort :: Int
  , machines :: [Machine]
  , prefix :: Int
  , pool :: Range
  , dns :: T.Text
  , listen :: Int
  , enrolment :: Enrolment
  , database :: FilePath
  , keys :: FilePath
  , hubKeyFile :: Maybe FilePath
  , agentListen :: Int
  , adminSocket :: FilePath
  , lockKeys :: [LockKeyConfig]
  , enrolmentKem :: FilePath
  , minRosterVersion :: Maybe Word64
  , recoveryKey :: Maybe T.Text
  , rosterDigest :: Maybe T.Text
  , tunnel :: Maybe Tunnel
  , network :: Maybe FilePath
  , limited :: Maybe (Map.Map T.Text T.Text)
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Coordinator

data Service = Service
  { address :: T.Text
  , name :: T.Text
  , url :: T.Text
  , limited :: Maybe [T.Text]
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Service

data Exit = Exit
  { address :: T.Text
  , name :: T.Text
  , resolver :: Maybe T.Text
  , limited :: Maybe [T.Text]
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Exit

data Agent = Agent
  { interface :: T.Text
  , coordinator :: T.Text
  , port :: Int
  , deliver :: Int
  , machines :: [Machine]
  , hubAddress :: T.Text
  , keys :: FilePath
  , names :: FilePath
  , domain :: T.Text
  , rotateEvery :: Int
  , edgeKeyFile :: Maybe FilePath
  , pool :: Range
  , edge :: Machine
  , state :: FilePath
  , lockKeys :: [LockKeyConfig]
  , minRosterVersion :: Maybe Word64
  , recoveryKey :: Maybe T.Text
  , publicAddressSources :: [T.Text]
  , hubPort :: Int
  , rosterDigest :: Maybe T.Text
  , directoryKey :: Maybe T.Text
  , tunnel :: Maybe Tunnel
  , prefix :: Maybe Int
  , services :: Maybe [Service]
  , limited :: Maybe (Map.Map T.Text T.Text)
  , name :: Maybe T.Text
  , drain :: Maybe AgentDrain
  , exits :: Maybe [Exit]
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Agent

data AgentDrain = AgentDrain
  { url :: T.Text
  , keys :: FilePath
  , members :: FilePath
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically AgentDrain

data Trusting = Trusting
  { lockKeys :: [LockKeyConfig]
  , recoveryKey :: Maybe T.Text
  , minRosterVersion :: Maybe Word64
  , pool :: Range
  , reservedKeys :: [T.Text]
  , reservedAddresses :: [T.Text]
  , hubAddress :: T.Text
  , deliverPort :: Int
  , rosterDigest :: Maybe T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Trusting

readConfig :: (FromJSON a) => FilePath -> IO (Either T.Text a)
readConfig path = mapLeft T.pack <$> eitherDecodeFileStrict path

{- | The one exit the hub at this address forwards to, since WireGuard gives a prefix to one peer of an interface: its own
when it offers one, otherwise the first machine in the operator's list.
-}
carriedExit :: T.Text -> [Exit] -> Maybe Exit
carriedExit hub exits = find (\exit -> exit.address == hub) exits <|> listToMaybe exits

-- | Only the hub and the machines it declares can be exits, by these addresses, once each, and never the edge.
checkExits :: [T.Text] -> T.Text -> Maybe [Exit] -> Either T.Text ()
checkExits declared edge exits = for_ (fold exits) \exit -> do
  when (length [() | other <- fold exits, other.address == exit.address || other.name == exit.name] > 1) (Left ("the exit " <> exit.name <> " at " <> exit.address <> " shares its name or address with another"))
  when (exit.address == edge || exit.address `notElem` declared) (Left ("the exit " <> exit.name <> " at " <> exit.address <> " is neither the hub nor a machine it declares"))
  when (any (isNothing . parseAddress) exit.resolver) (Left ("the resolver of the exit " <> exit.name <> " is not an IPv4 address"))
