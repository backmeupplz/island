module Island.Server.Pairs
  ( keepPairs
  , updatePairs
  , loadPairs
  , loadKept
  , keepPending
  , loadPending
  , publicFile
  , durably
  ) where

import Control.Concurrent (MVar, withMVar)
import Control.Concurrent.STM (TVar, atomically, newTVarIO, readTVarIO, writeTVar)
import Control.Exception (IOException, bracket, catch, try)
import Data.ByteString qualified as ByteString
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Text.Read qualified as TR
import Island.Core.Roster (wireGuardKey)
import System.Directory (doesFileExist, removeFile, renameFile)
import System.FilePath ((</>))
import System.Posix.Files (groupReadMode, otherReadMode, ownerReadMode, ownerWriteMode, setFileMode, unionFileModes)
import System.Posix.IO (OpenMode (..), closeFd, defaultFileFlags, openFd)
import System.Posix.Unistd (fileSynchronise)

keepPairs :: FilePath -> FilePath -> TVar (Map.Map T.Text T.Text) -> Map.Map T.Text T.Text -> IO ()
keepPairs state file pairs kept = do
  atomically (writeTVar pairs kept)
  let staging = state </> (file <> ".new")
  TIO.writeFile staging (T.unlines [key <> " " <> psk | (key, psk) <- Map.toList kept])
  sealed staging
  renameFile staging (state </> file)
  synced state

loadPairs :: FilePath -> FilePath -> IO (Map.Map T.Text T.Text)
loadPairs state file = do
  stored <- try @IOException (TIO.readFile (state </> file))
  pure (Map.fromList [(key, psk) | Right text <- [stored], [key, psk] <- fmap T.words (T.lines text), wireGuardKey key, wireGuardKey psk])

publicFile :: FilePath -> T.Text -> IO ()
publicFile path contents = do
  let staging = path <> ".new"
  TIO.writeFile staging contents
  setFileMode staging (ownerReadMode `unionFileModes` ownerWriteMode `unionFileModes` groupReadMode `unionFileModes` otherReadMode)
  renameFile staging path

durably :: FilePath -> ByteString.ByteString -> IO ()
durably path bytes = do
  let staging = path <> ".new"
  ByteString.writeFile staging bytes
  bracket (openFd staging WriteOnly defaultFileFlags) closeFd fileSynchronise
  renameFile staging path

updatePairs :: MVar () -> FilePath -> FilePath -> TVar (Map.Map T.Text T.Text) -> (Map.Map T.Text T.Text -> Map.Map T.Text T.Text) -> IO ()
updatePairs lock state file pairs change = withMVar lock \_ -> readTVarIO pairs >>= keepPairs state file pairs . change

keepPending :: MVar () -> FilePath -> TVar (Map.Map T.Text (T.Text, Integer, T.Text)) -> (Map.Map T.Text (T.Text, Integer, T.Text) -> Map.Map T.Text (T.Text, Integer, T.Text)) -> IO ()
keepPending lock state pending change = withMVar lock \_ -> do
  kept <- change <$> readTVarIO pending
  atomically (writeTVar pending kept)
  let staging = state </> "pending.new"
  TIO.writeFile staging (T.unlines [T.unwords [peer, fallback, T.pack (show at), expected] | (peer, (fallback, at, expected)) <- Map.toList kept])
  sealed staging
  renameFile staging (state </> "pending")
  synced state

loadPending :: FilePath -> IO (Map.Map T.Text (T.Text, Integer, T.Text))
loadPending state = do
  stored <- try @IOException (TIO.readFile (state </> "pending"))
  pure (Map.fromList [(peer, (fallback, at, expected)) | Right text <- [stored], [peer, fallback, stamp, expected] <- fmap T.words (T.lines text), all wireGuardKey [peer, fallback, expected], Right (at, "") <- [TR.decimal stamp]])

sealed :: FilePath -> IO ()
sealed staging = do
  setFileMode staging (ownerReadMode `unionFileModes` ownerWriteMode)
  bracket (openFd staging WriteOnly defaultFileFlags) closeFd fileSynchronise

loadKept :: FilePath -> FilePath -> FilePath -> IO (Map.Map T.Text T.Text)
loadKept state keys file = do
  stored <- doesFileExist (state </> file)
  if stored
    then loadPairs state file
    else do
      moved <- loadPairs keys file
      scratch <- newTVarIO Map.empty
      keepPairs state file scratch moved
      removeFile (keys </> file) `catch` \(_ :: IOException) -> pure ()
      pure moved

synced :: FilePath -> IO ()
synced directory = bracket (openFd directory ReadOnly defaultFileFlags) closeFd fileSynchronise
