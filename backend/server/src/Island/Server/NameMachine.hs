module Island.Server.NameMachine
  ( Keeping (..)
  , keepNamed
  ) where

import Control.Concurrent (threadDelay)
import Control.Exception (IOException, fromException, throwIO, try)
import Control.Monad (unless)
import Data.ByteString qualified as ByteString
import Data.Either (fromRight)
import Data.Foldable (for_)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Traversable (for)
import Island.Core.Names (renewAt)
import Island.Core.Ssh (safeName)
import Island.Server.Env (Clock (..), Journal (..), systemClock, trySync)
import Island.Server.HubService (HubClient (..), withHubIssuing)
import Island.Server.NameRequest (leafOf, makeTlsKey, requestFor)
import Island.Server.SshKeygen (placeFile)
import Lens.Family2 ((&), (.~), (^.))
import Peculiar.Rpc qualified as Rpc
import System.Directory (createDirectoryIfMissing, doesFileExist, renameFile)
import System.FilePath ((<.>), (</>))
import System.Posix.Files (setFileMode, setOwnerAndGroup)
import System.Posix.Types (GroupID)
import System.Posix.User (getGroupEntryForName, groupID)

data Keeping = Keeping
  { hub :: T.Text
  , port :: Int
  , state :: FilePath
  , group :: T.Text
  , names :: [T.Text]
  }

keepNamed :: Journal -> Keeping -> IO ()
keepNamed journal keeping = do
  for_ keeping.names \name -> unless (all safeName (T.splitOn "." name)) (failing ("not a name in lower case: " <> name))
  group <- groupID <$> getGroupEntryForName (T.unpack keeping.group)
  createDirectoryIfMissing True keeping.state
  setOwnerAndGroup keeping.state (-1) group
  setFileMode keeping.state 0o750
  let keep dues = do
        now <- systemClock.now
        next <- for dues \(name, due) -> if now < due then pure (name, due) else (name,) <$> attempt group name
        later <- systemClock.now
        -- Nothing happens before a certificate is due, so this sleeps until the first one is, an hour at a time because
        -- a suspended machine's clock stands still.
        threadDelay (fromInteger (max 1 (foldr (min . subtract later . snd) 3600 next)) * 1_000_000)
        keep next
  keep [(name, 0) | name <- keeping.names]
 where
  attempt group name = do
    outcome <- trySync (keepName journal keeping group name)
    now <- systemClock.now
    case outcome of
      Right due -> pure (max (now + 30) due)
      Left failure -> do
        let wait = if answered failure then 900 else 30
        journal.write ("no certificate for " <> name <> ", asking again in " <> T.pack (show wait) <> " s: " <> T.pack (show failure))
        pure (now + wait)
  -- What the hub has refused or failed at is no sooner mended, and asking spends the authority's limits; a hub that did
  -- not answer, or was busy with this machine's last call, may be back at once.
  answered failure = case fromException failure of
    Just (refusal :: Rpc.RpcError) -> refusal.status.code `notElem` [Rpc.Unavailable, Rpc.Aborted]
    Nothing -> False

-- | Has the name's certificate renewed when it is due, and answers when it next is.
keepName :: Journal -> Keeping -> GroupID -> T.Text -> IO Integer
keepName journal keeping group name = do
  made <- doesFileExist key
  unless made do
    wrote <- makeTlsKey (key <> ".new")
    unless wrote (failing "the TLS key was not made")
    renameFile (key <> ".new") key
  setOwnerAndGroup key (-1) group
  setFileMode key 0o640
  request <- requestFor key name >>= maybe (failing "the TLS key does not make a request") pure
  held <- fromRight Nothing <$> try @IOException (ByteString.readFile path >>= leafOf request name)
  now <- systemClock.now
  case held of
    Just validity | now < renewAt validity -> pure (renewAt validity)
    _ -> do
      answered <- withHubIssuing keeping.hub keeping.port \client -> client.certifyName (defMessage & #request .~ request)
      let chain = TE.encodeUtf8 (answered ^. #chain)
      validity <- leafOf request name chain >>= maybe (failing "the hub's certificate is not for this key and name") pure
      placeFile 0o644 path chain
      journal.write ("a certificate for " <> name <> " until " <> T.pack (show (snd validity)))
      pure (renewAt validity)
 where
  key = keeping.state </> T.unpack name <.> "key"
  path = keeping.state </> T.unpack name <.> "crt"

failing :: T.Text -> IO a
failing = throwIO . userError . T.unpack
