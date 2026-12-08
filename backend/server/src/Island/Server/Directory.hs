module Island.Server.Directory
  ( signingKey
  , keepPublishing
  , keepLearning
  ) where

import Control.Concurrent.Async (mapConcurrently, withAsync)
import Control.Concurrent.STM (TVar, atomically, check, orElse, readTVar, readTVarIO, registerDelay, retry, writeTVar)
import Control.Exception (throwIO)
import Control.Monad (unless, void, when)
import Data.ByteString qualified as ByteString
import Data.Either (isRight)
import Data.Foldable (for_)
import Data.ProtoLens (defMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Island.Core.Address (parseAddress, renderAddress)
import Island.Core.Roster (Roster (..))
import Island.Core.Sampler (Transition (..))
import Island.Server.Config (Agent (..))
import Island.Server.Env (Journal (..), trySync)
import Island.Server.Fetch (Fetcher, fetchSmall, newFetcher)
import Island.Server.Hub (Hub (..))
import Island.Server.IslandService (IslandClient (..))
import Island.Server.Lock (LockPrivate (..), LockPublic (..), lockKeyPair)
import Island.Server.NetworkEvents (onRouteEvents)
import Island.Server.Roster (Verified (..))
import Island.Server.Sampler (heard, listen)
import Island.Server.Sightings (View (..), signView, viewOf)
import Island.Server.Tagged (briefly, calling)
import Lens.Family2 ((&), (.~))
import System.Directory (createDirectoryIfMissing, doesFileExist)
import System.FilePath ((</>))
import System.Posix.Files (ownerModes, ownerReadMode, ownerWriteMode, setFileMode, unionFileModes)

signingKey :: Maybe T.Text -> FilePath -> IO (Either T.Text (LockPublic, LockPrivate))
signingKey pinned directory = do
  made <- doesFileExist (directory </> "ml-dsa.key")
  if made
    then Right <$> ((,) <$> (LockPublic <$> part "ed25519.pub" <*> part "ml-dsa.pub") <*> (LockPrivate <$> part "ed25519.key" <*> part "ml-dsa.key"))
    else
      if not (all T.null pinned)
        then pure (Left "the directory key is pinned in every app but missing here; restore it rather than make a new one")
        else Right <$> fresh
 where
  part file = ByteString.readFile (directory </> file)
  fresh = do
    (public, private) <- lockKeyPair >>= maybe (throwIO (userError "the directory signing key could not be made")) pure
    createDirectoryIfMissing True directory
    setFileMode directory ownerModes
    let write file bytes = ByteString.writeFile (directory </> file) bytes >> setFileMode (directory </> file) (ownerReadMode `unionFileModes` ownerWriteMode)
    write "ed25519.key" private.ed25519
    write "ml-dsa.key" private.mlDsa
    write "ed25519.pub" public.ed25519
    write "ml-dsa.pub" public.mlDsa
    pure (public, private)

keepPublishing :: Hub -> TVar (Maybe Verified) -> IO ()
keepPublishing hub current = listen hub.sampler >>= go Nothing 0
 where
  observed = (,,) <$> readTVar hub.members <*> (fmap (.roster.version) <$> readTVar current) <*> readTVar hub.publicEndpoint
  go previous published listener = do
    inputs <- atomically observed
    view <- readTVarIO current >>= \held -> viewOf hub held False []
    let undated = view{issued = 0}
        due = previous /= Just undated || view.issued - published >= resignAfter
    outcome <- if due then trySync (publish view) else pure (Right ())
    either (\failure -> hub.journal.write ("the directory was not published: " <> T.pack (show failure))) pure outcome
    let (previous', published') = if due && isRight outcome then (Just undated, view.issued) else (previous, published)
    -- Directory freshness: re-signed every resignAfter seconds so no reader ages it out. A failed publish is
    -- tried again on the next change, with a 30 s retry as its one backstop. Otherwise it waits for a change.
    resign <- registerDelay (fromIntegral (if isRight outcome then max 1 (published' + resignAfter - view.issued) else 30) * 1_000_000)
    let changed = (observed >>= check . (/= inputs)) `orElse` (readTVar resign >>= check)
        -- While publishing fails, only a link coming alive or moving retries it; other transitions are drained.
        quietly = atomically ((True <$ changed) `orElse` (any reviving <$> heard listener)) >>= \woke -> unless woke quietly
        reviving = \case
          Alive _ -> True
          Moved _ _ -> True
          _ -> False
    if isRight outcome then atomically (void (heard listener) `orElse` changed) else quietly
    go previous' published' listener
  publish view = do
    signed <- signView hub.signing view >>= maybe (throwIO (userError "the directory could not be signed")) pure
    void (calling hub.remote "Publish" briefly \remote -> remote.publish (defMessage & #directory .~ signed))

resignAfter :: Integer
resignAfter = 120

keepLearning :: Hub -> IO ()
keepLearning hub = do
  fetcher <- newFetcher
  let asked = atomically (writeTVar hub.asking (Just "a network change"))
      learn settled = do
        -- Asked when netlink reports a local address or route change, or the edge sees home's endpoint move. The one
        -- backstop asks once an hour, or after a minute when the last ask found no agreed answer, and says so.
        backstop <- registerDelay (if settled then 3_600_000_000 else 60_000_000)
        reason <- atomically ((Just <$> (readTVar hub.asking >>= maybe retry pure) <* writeTVar hub.asking Nothing) `orElse` (Nothing <$ (readTVar backstop >>= check)))
        when (null reason && not settled) (hub.journal.write "the hub's public address is still unknown; asking again")
        for_ reason \why -> when (why /= "the agent started") (hub.journal.write ("asking for the hub's public address after " <> why))
        answers <- mapConcurrently (ask fetcher) hub.config.publicAddressSources
        case answers of
          first : rest
            | Just address <- first
            , all (== first) rest -> do
                before <- readTVarIO hub.publicEndpoint
                let endpoint = (address, hub.config.hubPort)
                when (before /= Just endpoint) do
                  atomically (writeTVar hub.publicEndpoint (Just endpoint))
                  hub.journal.write (maybe (if settled then "the backstop found the hub's public address changed unnoticed" else "the hub's public address changed on asking again") ("the hub's public address changed, asked after " <>) reason)
                learn True
          _ -> learn False
  withAsync (onRouteEvents hub.journal asked) \_ -> learn True
 where
  ask :: Fetcher -> T.Text -> IO (Maybe T.Text)
  ask fetcher source =
    trySync (fetchSmall fetcher source) >>= \case
      Right (Right bytes)
        | Right text <- T.strip <$> TE.decodeUtf8' bytes
        , Just address <- parseAddress text
        , renderAddress address == text ->
            pure (Just text)
      _ -> pure Nothing
