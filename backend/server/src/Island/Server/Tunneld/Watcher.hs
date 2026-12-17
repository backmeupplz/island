module Island.Server.Tunneld.Watcher
  ( watchEvents
  ) where

import Control.Exception (IOException, bracket, try)
import Data.ByteString.Lazy qualified as Lazy
import Data.Foldable (traverse_)
import Data.Text qualified as T
import Island.Server.Tunneld.Message (Reply (..), Request (..), decodeReply, encodeRequest, frame)
import Island.Server.Tunneld.Serve (receiveFrame)
import Network.Socket (Family (..), SockAddr (..), SocketType (..), close, connect, defaultProtocol, socket)
import Network.Socket.ByteString.Lazy (sendAll)

watchEvents :: FilePath -> (Lazy.ByteString -> IO ()) -> IO (Either T.Text ())
watchEvents path each =
  try @IOException
    ( bracket (socket AF_UNIX Stream defaultProtocol) close \connection -> do
        connect connection (SockAddrUnix path)
        sendAll connection (frame (encodeRequest Watch))
        receiveFrame connection >>= \case
          Just reply | decodeReply (Lazy.fromStrict reply) == Right Watching -> do
            let go = receiveFrame connection >>= traverse_ (\event -> each (Lazy.fromStrict event) >> go)
            Right <$> go
          Just reply -> pure (Left (T.pack (show reply)))
          Nothing -> pure (Left "the helper closed the connection")
    )
    >>= \case
      Left failure -> pure (Left (T.pack (show failure)))
      Right outcome -> pure outcome
