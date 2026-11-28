module Island.Server.Tunneld.Secrets
  ( secretRead
  , secretWrite
  , secretDelete
  , secretFile
  ) where

import Control.Exception (IOException, try)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32)
import Island.Server.Tunneld.Message (Problem (..), Reply (..))
import System.Directory (createDirectoryIfMissing, doesFileExist, removeFile, renameFile)
import System.FilePath ((</>))
import System.Posix.Files (setFileMode)

secretFile :: FilePath -> Word32 -> T.Text -> Maybe FilePath
secretFile state uid key
  | T.null key || ByteString.length encoded > 128 = Nothing
  | otherwise = Just (state </> ("secrets-" <> show uid) </> T.unpack (TE.decodeUtf8 (Base16.encode encoded)))
 where
  encoded = TE.encodeUtf8 key

refused :: T.Text -> Reply
refused key = Failed TunnelProblem ("not a key the helper keeps: " <> T.take 40 key)

secretRead :: FilePath -> Word32 -> T.Text -> IO Reply
secretRead state uid key = case secretFile state uid key of
  Nothing -> pure (refused key)
  Just path -> do
    present <- doesFileExist path
    if not present
      then pure (Kept Nothing)
      else
        try @IOException (ByteString.readFile path) >>= \case
          Right stored -> pure (Kept (Just (TE.decodeUtf8Lenient stored)))
          Left failure -> pure (Failed TunnelProblem ("the secret cannot be read: " <> T.pack (show failure)))

secretWrite :: FilePath -> Word32 -> T.Text -> T.Text -> IO Reply
secretWrite state uid key value = case secretFile state uid key of
  Nothing -> pure (refused key)
  Just path -> do
    let directory = state </> ("secrets-" <> show uid)
        fresh = path <> ".new"
    written <- try @IOException do
      createDirectoryIfMissing True directory
      setFileMode directory 0o700
      ByteString.writeFile fresh ""
      setFileMode fresh 0o600
      ByteString.writeFile fresh (TE.encodeUtf8 value)
      renameFile fresh path
    pure (either (\failure -> Failed TunnelProblem ("the secret cannot be kept: " <> T.pack (show failure))) (const Done) written)

secretDelete :: FilePath -> Word32 -> T.Text -> IO Reply
secretDelete state uid key = case secretFile state uid key of
  Nothing -> pure (refused key)
  Just path -> do
    present <- doesFileExist path
    if not present
      then pure Done
      else either (\failure -> Failed TunnelProblem ("the secret cannot be removed: " <> T.pack (show (failure :: IOException)))) (const Done) <$> try (removeFile path)
