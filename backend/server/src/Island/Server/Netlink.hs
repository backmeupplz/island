module Island.Server.Netlink
  ( Channel
  , withChannel
  , exchange
  , transact
  , genericFamily
  , routeFamily
  , netfilterFamily
  , resolveFamily
  , addressGroups
  , linkGroups
  , watchChanges
  ) where

import Control.Exception (IOException, bracket, try)
import Control.Monad (forever)
import Data.Bits ((.&.), (.|.))
import Data.ByteString qualified as ByteString
import Data.Foldable (for_)
import Data.IORef (IORef, atomicModifyIORef', newIORef)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Word (Word16, Word32)
import Foreign.C.Types (CInt)
import Island.Core.Netlink
import Network.Socket (Family, Socket, SocketOption (SockOpt), close, setSocketOption, socket, pattern GeneralFamily, pattern Raw)
import Network.Socket.ByteString (recv, sendAll)
import System.Timeout (timeout)

data Channel = Channel
  { socket :: Socket
  , counter :: IORef Word32
  }

netlink :: Family
netlink = GeneralFamily 16

genericFamily :: CInt
genericFamily = 16

routeFamily :: CInt
routeFamily = 0

netfilterFamily :: CInt
netfilterFamily = 12

withChannel :: CInt -> (Channel -> IO (Either NetlinkError a)) -> IO (Either NetlinkError a)
withChannel protocol use =
  try @IOException (bracket (socket netlink Raw protocol) close \opened -> newIORef 1 >>= use . Channel opened) >>= \case
    Left failure -> pure (Left (SocketFailed (T.pack (show failure))))
    Right outcome -> pure outcome

exchange :: Channel -> Word16 -> Word16 -> ByteString.ByteString -> IO (Either NetlinkError [Message])
exchange channel kind flags payload = do
  number <- atomicModifyIORef' channel.counter \current -> (current + 1, current)
  outcome <-
    try @IOException
      ( timeout 5_000_000 do
          sendAll channel.socket (encodeMessage Message{kind, flags = flags .|. requestFlag, sequence = number, port = 0, payload})
          collect number []
      )
  pure case outcome of
    Left failure -> Left (SocketFailed (T.pack (show failure)))
    Right Nothing -> Left Unanswered
    Right (Just answer) -> answer
 where
  dumping = flags .&. dumpFlags == dumpFlags
  acknowledging = flags .&. ackFlag /= 0
  collect number gathered = do
    received <- recv channel.socket 65536
    case decodeMessages received of
      Left problem -> pure (Left problem)
      Right messages -> settle number gathered [message | message <- messages, message.sequence == number]
  settle number gathered = \case
    [] -> collect number gathered
    message : rest -> case reply message of
      Left problem -> pure (Left problem)
      Right (Failed errno) -> pure (Left (Refused errno))
      Right Acknowledged -> pure (Right (reverse gathered))
      Right Done -> pure (Right (reverse gathered))
      Right (Data answer)
        | dumping || acknowledging || answer.flags .&. multiFlag /= 0 -> settle number (answer : gathered) rest
        | otherwise -> pure (Right (reverse (answer : gathered)))

resolveFamily :: Channel -> T.Text -> IO (Either NetlinkError Word16)
resolveFamily channel name = do
  answered <- exchange channel controlFamily 0 (encodeGeneric (familyRequest name))
  pure case answered of
    Left (Refused _) -> Left (NoFamily name)
    Left problem -> Left problem
    Right (message : _) -> decodeGeneric message.payload >>= familyIdentifier name
    Right [] -> Left (NoFamily name)

transact :: Channel -> [Message] -> IO (Either NetlinkError ())
transact channel messages = do
  outcome <-
    try @IOException
      ( timeout 5_000_000 do
          sendAll channel.socket (foldMap encodeMessage messages)
          settle (Set.fromList [message.sequence | message <- messages, message.flags .&. ackFlag /= 0])
      )
  pure case outcome of
    Left failure -> Left (SocketFailed (T.pack (show failure)))
    Right Nothing -> Left Unanswered
    Right (Just answer) -> answer
 where
  settle waiting
    | Set.null waiting = pure (Right ())
    | otherwise = do
        received <- recv channel.socket 65536
        case decodeMessages received of
          Left problem -> pure (Left problem)
          Right answers -> case [errno | answer <- answers, Right (Failed errno) <- [reply answer]] of
            errno : _ -> pure (Left (Refused errno))
            [] -> settle (foldr (Set.delete . (.sequence)) waiting [answer | answer <- answers, Right Acknowledged <- [reply answer]])

addressGroups :: [Int]
addressGroups = [5, 7, 9, 11]

linkGroups :: [Int]
linkGroups = [1]

watchChanges :: [Int] -> IO () -> IO (Either NetlinkError ())
watchChanges groups changed =
  withChannel routeFamily \channel ->
    try @IOException (for_ groups (setSocketOption channel.socket (SockOpt 270 1)) >> forever (recv channel.socket 65536 >> changed)) >>= \case
      Left failure -> changed >> pure (Left (SocketFailed (T.pack (show failure))))
      Right never -> pure never
