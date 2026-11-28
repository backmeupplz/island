module Island.Core.Dump
  ( Endpoint (..)
  , PeerState (..)
  , DumpError (..)
  , parseDump
  , parseEndpoint
  , renderEndpoint
  ) where

import Data.Text qualified as T
import Data.Text.Read qualified as Read
import Data.Word (Word16)

data Endpoint = Endpoint
  { host :: T.Text
  , port :: Word16
  }
  deriving stock (Eq, Ord, Show)

data PeerState = PeerState
  { publicKey :: T.Text
  , endpoint :: Maybe Endpoint
  , latestHandshake :: Integer
  }
  deriving stock (Eq, Show)

data DumpError
  = NoInterfaceLine
  | MalformedPeerLine T.Text
  deriving stock (Eq, Show)

parseDump :: T.Text -> Either DumpError [PeerState]
parseDump text = case filter (not . T.null) (T.lines text) of
  [] -> Left NoInterfaceLine
  _ : peers -> traverse peer peers

peer :: T.Text -> Either DumpError PeerState
peer line = case T.splitOn "\t" line of
  publicKey : _ : endpoint : _ : handshake : _
    | Right (latestHandshake, "") <- Read.decimal handshake ->
        Right PeerState{publicKey, endpoint = parseEndpoint endpoint, latestHandshake}
  _ -> Left (MalformedPeerLine line)

parseEndpoint :: T.Text -> Maybe Endpoint
parseEndpoint text = do
  let (hostPart, portPart) = T.breakOnEnd ":" text
  host <- T.stripSuffix ":" hostPart
  port <- case Read.decimal portPart of
    Right (value, "") | value <= (65535 :: Integer) -> Just (fromInteger value)
    _ -> Nothing
  let bare = maybe host (T.dropEnd 1) (T.stripPrefix "[" host)
  if T.null bare then Nothing else Just Endpoint{host = bare, port}

renderEndpoint :: Endpoint -> T.Text
renderEndpoint endpoint
  | T.any (== ':') endpoint.host = "[" <> endpoint.host <> "]:" <> port
  | otherwise = endpoint.host <> ":" <> port
 where
  port = T.pack (show endpoint.port)
