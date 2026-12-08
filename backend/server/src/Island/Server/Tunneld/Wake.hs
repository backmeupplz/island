module Island.Server.Tunneld.Wake
  ( resumed
  , sleepRule
  , onResume
  ) where

import Control.Concurrent (threadDelay)
import Control.Exception (IOException, try)
import Control.Monad (forever, when)
import Data.Aeson (Value (..), withObject, (.:))
import Data.Aeson qualified as Aeson
import Data.Aeson.Types (parseMaybe)
import Data.ByteString qualified as ByteString
import Data.ByteString.Char8 qualified as Char8
import Data.Text qualified as T
import Island.Server.Env (Journal (..))
import System.Directory (findExecutable)
import System.IO (Handle, hIsEOF)
import System.Process (CreateProcess (..), StdStream (..), proc, waitForProcess, withCreateProcess)

-- | logind's signal before and after sleep, from logind alone: no other client can send as org.freedesktop.login1.
sleepRule :: String
sleepRule = "type='signal',sender='org.freedesktop.login1',path='/org/freedesktop/login1',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'"

-- | Whether one line of `busctl --json=short monitor` is logind's PrepareForSleep(false): the machine woke.
resumed :: ByteString.ByteString -> Bool
resumed line = Just True == (Aeson.decodeStrict line >>= parseMaybe parser)
 where
  parser = withObject "message" \fields -> do
    member <- fields .: "member"
    payload <- fields .: "payload"
    arguments <- withObject "payload" (.: "data") payload
    pure (member == ("PrepareForSleep" :: T.Text) && arguments == [Bool False])

-- | Runs react each time the machine wakes from sleep, as logind announces it on the system bus.
onResume :: Journal -> IO () -> IO ()
onResume journal react =
  findExecutable "busctl" >>= \case
    Nothing -> do
      journal.write "busctl is not on this machine: a wake from sleep is noticed by its network events alone"
      forever (threadDelay maxBound)
    Just tool -> forever do
      outcome <- try @IOException $ withCreateProcess (proc tool ["--system", "--json=short", "monitor", "--match=" <> sleepRule]){std_out = CreatePipe, std_in = NoStream} \_ out _ process -> do
        traverse (reading react) out >> waitForProcess process
      journal.write ("logind's sleep signals are not watched: " <> either (T.pack . show) (T.pack . show) outcome)
      -- The one backstop, logged: the system bus went away, so look for it again in a minute.
      threadDelay 60_000_000

reading :: IO () -> Handle -> IO ()
reading react out = do
  ended <- hIsEOF out
  if ended
    then pure ()
    else do
      line <- Char8.hGetLine out
      when (resumed line) react
      reading react out
