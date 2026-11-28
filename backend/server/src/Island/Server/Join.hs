module Island.Server.Join
  ( Joining (..)
  , Joined (..)
  , Peer (..)
  , join
  ) where

import Control.Exception (throwIO)
import Data.Aeson (ToJSON)
import Data.ByteString.Base64 qualified as Base64
import Data.Either.Extra (eitherToMaybe)
import Data.ProtoLens (decodeMessage, defMessage, encodeMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic, Generically (..))
import Island.Core.Dump (Endpoint (..), renderEndpoint)
import Island.Core.Keys (Enrolled (..), enrolled, seal, unseal)
import Island.Server.Coordinator (EnrolmentClient (..))
import Island.Server.Kem (Encapsulated (..), decapsulate, encapsulate, keyPair)
import Island.Server.Random (Random (..), systemRandom)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import Proto.Island.V1.Island qualified as Wire

data Peer = Peer
  { publicKey :: T.Text
  , presharedKey :: T.Text
  , endpoint :: T.Text
  , allowedIps :: [T.Text]
  }
  deriving stock (Eq, Show, Generic)
  deriving (ToJSON) via Generically Peer

data Joined = Joined
  { address :: T.Text
  , prefix :: Int
  , dns :: T.Text
  , hub :: Peer
  , edge :: Peer
  , coordinator :: T.Text
  }
  deriving stock (Eq, Show, Generic)
  deriving (ToJSON) via Generically Joined

data Joining = Joining
  { host :: T.Text
  , port :: Int
  , edgeKem :: T.Text
  , invitation :: Either T.Text T.Text
  , name :: T.Text
  , publicKey :: T.Text
  }

join :: Joining -> IO Joined
join Joining{..} =
  Rpc.withNativeClient Rpc.Plaintext host port \transport -> do
    let remote = Rpc.client Rpc.defaultOptions{Rpc.deadline = Just (Rpc.seconds 15)} transport :: EnrolmentClient
    (kemPublic, kemPrivate) <- keyPair >>= either (throwIO . userError . show) pure
    sealing <- either (throwIO . userError) pure (Base64.decode (TE.encodeUtf8 edgeKem)) >>= encapsulate >>= either (throwIO . userError . show) pure
    let secrets =
          defMessage
            & #name .~ name
            & #publicKey .~ publicKey
            & #kemPublicKey .~ kemPublic
            & either (#code .~) (#pin .~) invitation
            :: Wire.EnrolSecrets
    reply <- remote.enrol (defMessage & #edgeKemCiphertext .~ sealing.ciphertext & #sealed .~ seal sealing.secret "island/v1 enrol request" (encodeMessage secrets))
    membership <- maybe (throwIO (userError "the edge's reply did not open")) pure (unseal sealing.secret "island/v1 enrol reply" (reply ^. #sealed) >>= eitherToMaybe . decodeMessage)
    secret <- decapsulate kemPrivate (membership ^. #kemCiphertext) >>= either (throwIO . userError . show) pure
    keys <- either (throwIO . userError . show) pure (enrolled secret)
    throwaway <- systemRandom.throwaway
    pure (joined keys throwaway membership)

joined :: Enrolled -> T.Text -> Wire.Membership -> Joined
joined keys throwaway membership =
  Joined
    { address = membership ^. #address
    , prefix = fromIntegral (membership ^. #prefix)
    , dns = membership ^. #dns
    , hub = peer throwaway (membership ^. #hub)
    , edge = peer keys.edge (membership ^. #edge)
    , coordinator = membership ^. #coordinator
    }
 where
  peer presharedKey endpoint =
    Peer
      { publicKey = endpoint ^. #publicKey
      , presharedKey
      , endpoint = renderEndpoint Endpoint{host = endpoint ^. #host, port = fromIntegral (endpoint ^. #port)}
      , allowedIps = endpoint ^. #allowedIps
      }
