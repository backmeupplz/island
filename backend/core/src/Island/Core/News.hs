module Island.Core.News
  ( Reader (..)
  , Partner (..)
  , Glimpse (..)
  , isNews
  ) where

import Data.ByteString qualified as ByteString
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word64)
import Island.Core.Dump (Endpoint)
import Island.Core.Mesh (partners)

data Reader = Reader
  { hub :: T.Text
  , limited :: Set.Set T.Text
  , me :: T.Text
  }
  deriving stock (Eq, Show)

data Partner = Partner
  { publicKey :: T.Text
  , endpoint :: Endpoint
  , candidates :: [Endpoint]
  , start :: ByteString.ByteString
  }
  deriving stock (Eq, Show)

data Glimpse = Glimpse
  { seen :: [Partner]
  , alive :: Set.Set T.Text
  , version :: Word64
  , hubAt :: Maybe (T.Text, Int)
  , near :: [Endpoint]
  , services :: [(T.Text, T.Text, T.Text)]
  , drain :: Maybe (T.Text, ByteString.ByteString, ByteString.ByteString)
  }
  deriving stock (Eq, Show)

isNews :: Reader -> Glimpse -> Glimpse -> Bool
isNews reader before after = shown before /= shown after
 where
  shown glimpse =
    glimpse
      { seen = partners reader.hub reader.limited reader.me (.publicKey) glimpse.seen
      , alive = Set.fromList (partners reader.hub reader.limited reader.me id (Set.toList glimpse.alive))
      }
