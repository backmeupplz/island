module Island.Server.Tunneld.Logbook
  ( Logbook (..)
  , Entry (..)
  , logLimit
  , newLogbook
  , record
  , recorded
  , readLog
  , line
  , wantedBy
  , setWantedBy
  ) where

import Control.Concurrent.MVar (MVar, newMVar, withMVar)
import Control.Exception (IOException, try)
import Control.Monad (void, when)
import Data.ByteString qualified as ByteString
import Data.Either (fromRight)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Time (ZonedTime, defaultTimeLocale, formatTime, getZonedTime)
import Data.Word (Word32)
import Island.Server.Env (Journal (..))
import System.Directory (doesFileExist, getFileSize, renameFile)
import System.FilePath ((</>))
import System.Posix.Files (setFileMode)

data Logbook = Logbook
  { state :: FilePath
  , journal :: Journal
  , lock :: MVar ()
  }

data Entry = Entry
  { uid :: Word32
  , origin :: T.Text
  , category :: T.Text
  , failed :: Bool
  , message :: T.Text
  }

logLimit :: Integer
logLimit = 1_000_000

newLogbook :: FilePath -> Journal -> IO Logbook
newLogbook state journal = Logbook state journal <$> newMVar ()

logFile :: FilePath -> Word32 -> FilePath
logFile state uid = state </> ("log-" <> show uid)

line :: ZonedTime -> T.Text -> T.Text -> Bool -> T.Text -> T.Text
line now origin category failed message =
  T.pack (formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%S%3Q%Ez" now)
    <> " "
    <> origin
    <> " "
    <> category
    <> (if failed then " error" else "")
    <> ": "
    <> T.replace "\n" " " message
    <> "\n"

record :: Logbook -> Entry -> IO ()
record book entry = void (recorded book entry)

-- | Writes the entry and answers the line it wrote, without its newline, so the helper can push it as it is kept.
recorded :: Logbook -> Entry -> IO T.Text
recorded book entry = do
  now <- getZonedTime
  book.journal.write ("uid " <> T.pack (show entry.uid) <> " " <> entry.origin <> " " <> entry.category <> (if entry.failed then " error" else "") <> ": " <> entry.message)
  let written = line now entry.origin entry.category entry.failed entry.message
  withMVar book.lock \() -> void $ try @IOException do
    let path = logFile book.state entry.uid
    present <- doesFileExist path
    size <- if present then getFileSize path else pure 0
    when (size >= logLimit) (renameFile path (path <> ".1"))
    fresh <- not <$> doesFileExist path
    ByteString.appendFile path (TE.encodeUtf8 written)
    when fresh (setFileMode path 0o600)
  pure (T.dropWhileEnd (== '\n') written)

readLog :: Logbook -> Word32 -> IO T.Text
readLog book uid = withMVar book.lock \() -> do
  let path = logFile book.state uid
  parts <- traverse (\each -> fromRight "" <$> try @IOException (ByteString.readFile each)) [path <> ".1", path]
  pure (TE.decodeUtf8Lenient (ByteString.concat parts))

wantedFile :: FilePath -> Word32 -> FilePath
wantedFile state uid = state </> ("wanted-" <> show uid)

wantedBy :: FilePath -> Word32 -> IO Bool
wantedBy state uid =
  try @IOException (ByteString.readFile (wantedFile state uid)) >>= \case
    Right "off" -> pure False
    _ -> pure True

setWantedBy :: FilePath -> Word32 -> Bool -> IO ()
setWantedBy state uid on = do
  let path = wantedFile state uid
  ByteString.writeFile (path <> ".new") (if on then "on" else "off")
  setFileMode (path <> ".new") 0o600
  renameFile (path <> ".new") path
