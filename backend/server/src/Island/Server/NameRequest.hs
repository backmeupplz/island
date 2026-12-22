module Island.Server.NameRequest
  ( makeTlsKey
  , requestFor
  , requests
  , leafOf
  ) where

import Data.ByteString qualified as ByteString
import Data.ByteString.Internal qualified as Internal
import Data.ByteString.Unsafe (unsafeUseAsCStringLen)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Foreign.C.String (CString, withCString)
import Foreign.C.Types (CInt (..), CLLong, CUChar)
import Foreign.Marshal.Alloc (alloca)
import Foreign.Ptr (Ptr, castPtr)
import Foreign.Storable (peek)

foreign import ccall unsafe "island_tls_key" c_tlsKey :: CString -> IO CInt
foreign import ccall unsafe "island_request" c_request :: CString -> CString -> Ptr CUChar -> CInt -> IO CInt
foreign import ccall unsafe "island_requests" c_requests :: Ptr CUChar -> CInt -> CString -> IO CInt
foreign import ccall unsafe "island_leaf" c_leaf :: CString -> CInt -> Ptr CUChar -> CInt -> CString -> Ptr CLLong -> Ptr CLLong -> IO CInt

makeTlsKey :: FilePath -> IO Bool
makeTlsKey path = (== 1) <$> withCString path c_tlsKey

-- | A certificate request, DER, for this one name and signed by the key in this file.
requestFor :: FilePath -> T.Text -> IO (Maybe ByteString.ByteString)
requestFor key name = do
  request <- withCString key \keyPtr -> ByteString.useAsCString (TE.encodeUtf8 name) \namePtr ->
    Internal.createAndTrim 4096 \out -> fromIntegral <$> c_request keyPtr namePtr (castPtr out) 4096
  pure (if ByteString.null request then Nothing else Just request)

-- | Whether these bytes are exactly the request 'requestFor' makes for this name, whoever made them.
requests :: ByteString.ByteString -> T.Text -> IO Bool
requests request name = (== 1) <$> unsafeUseAsCStringLen request \(bytes, size) -> ByteString.useAsCString (TE.encodeUtf8 name) (c_requests (castPtr bytes) (fromIntegral size))

-- | From when until when the chain's first certificate is valid, when it is for the request's key and this name.
leafOf :: ByteString.ByteString -> T.Text -> ByteString.ByteString -> IO (Maybe (Integer, Integer))
leafOf request name chain =
  unsafeUseAsCStringLen chain \(chainPtr, chainSize) -> unsafeUseAsCStringLen request \(bytes, size) ->
    ByteString.useAsCString (TE.encodeUtf8 name) \namePtr -> alloca \after -> alloca \before -> do
      ok <- c_leaf chainPtr (fromIntegral chainSize) (castPtr bytes) (fromIntegral size) namePtr after before
      if ok == 1 then (\from to -> Just (toInteger from, toInteger to)) <$> peek after <*> peek before else pure Nothing
