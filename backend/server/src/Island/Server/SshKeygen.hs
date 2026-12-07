module Island.Server.SshKeygen
  ( keygen
  , makeKey
  , readPublicKey
  , placeFile
  ) where

import Control.Exception (IOException, try)
import Data.Bifunctor (first)
import Data.ByteString qualified as ByteString
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Island.Core.Ssh (parsePublicKey)
import System.Directory (doesFileExist, renameFile)
import System.Exit (ExitCode (..))
import System.Posix.Files (setFileMode)
import System.Posix.Types (FileMode)
import System.Process (readProcessWithExitCode)

keygen :: [T.Text] -> IO (Either T.Text ())
keygen arguments =
  try @IOException (readProcessWithExitCode "ssh-keygen" (fmap T.unpack arguments) "") >>= \case
    Left failure -> pure (Left (T.pack (show failure)))
    Right (ExitSuccess, _, _) -> pure (Right ())
    Right (ExitFailure code, _, problem) -> pure (Left ("ssh-keygen exited with " <> T.pack (show code) <> ": " <> T.strip (T.pack problem)))

makeKey :: FilePath -> T.Text -> IO (Either T.Text ())
makeKey path comment =
  doesFileExist path >>= \case
    True -> pure (Right ())
    False -> keygen ["-q", "-t", "ed25519", "-N", "", "-C", comment, "-f", T.pack path]

readPublicKey :: FilePath -> IO (Either T.Text ByteString.ByteString)
readPublicKey path =
  try @IOException (ByteString.readFile path) >>= \case
    Left failure -> pure (Left (T.pack (show failure)))
    Right bytes -> pure (first (T.pack . show) (parsePublicKey (TE.decodeLatin1 bytes)))

placeFile :: FileMode -> FilePath -> ByteString.ByteString -> IO ()
placeFile mode path bytes = do
  let staging = path <> ".new"
  ByteString.writeFile staging bytes
  setFileMode staging mode
  renameFile staging path
