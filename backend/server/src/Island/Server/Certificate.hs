module Island.Server.Certificate
  ( CertificateError (..)
  , ensureCertificate
  , fingerprintFile
  ) where

import Control.Exception (IOException, try)
import Data.ByteString qualified as ByteString
import Data.ByteString.Base16 qualified as Base16
import Data.ByteString.Internal qualified as Internal
import Data.Char (toUpper)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Foreign.C.String (CString, withCString)
import Foreign.C.Types (CInt (..), CUChar)
import Foreign.Ptr (Ptr, castPtr)
import System.FilePath (replaceExtension)

foreign import ccall unsafe "island_self_signed" c_selfSigned :: CString -> CString -> Ptr CUChar -> IO CInt
foreign import ccall unsafe "island_fingerprint" c_fingerprint :: CString -> Ptr CUChar -> IO CInt

data CertificateError
  = NotMade FilePath
  | NotReadable FilePath
  deriving stock (Eq, Show)

fingerprintFile :: FilePath -> FilePath
fingerprintFile certificate = replaceExtension certificate "sha256"

nonEmpty :: FilePath -> IO Bool
nonEmpty path = not . all ByteString.null <$> try @IOException (ByteString.readFile path)

ensureCertificate :: FilePath -> FilePath -> IO (Either CertificateError T.Text)
ensureCertificate certificate key = do
  present <- and <$> traverse nonEmpty [certificate, key]
  made <-
    if present
      then pure True
      else withCString certificate \certificatePtr -> withCString key \keyPtr -> do
        (_, ok) <- Internal.createUptoN' 32 \digestPtr -> (32,) <$> c_selfSigned certificatePtr keyPtr (castPtr digestPtr)
        pure (ok == 1)
  if not made
    then pure (Left (NotMade certificate))
    else do
      (digest, ok) <- withCString certificate \certificatePtr -> Internal.createUptoN' 32 \digestPtr -> (32,) <$> c_fingerprint certificatePtr (castPtr digestPtr)
      if ok /= 1
        then pure (Left (NotReadable certificate))
        else do
          let hex = T.map toUpper (TE.decodeUtf8 (Base16.encode digest))
          TIO.writeFile (fingerprintFile certificate) (hex <> "\n")
          pure (Right hex)
