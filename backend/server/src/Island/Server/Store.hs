module Island.Server.Store
  ( Stored (..)
  , Store (..)
  , HasStore (..)
  , openStore
  ) where

import Control.Monad (unless, when)
import Data.ByteString qualified as ByteString
import Data.Either.Extra (eitherToMaybe)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.ProtoLens (decodeMessage)
import Data.ProtoLens.Labels ()
import Data.Text qualified as T
import Data.Word (Word64)
import Database.Beam
import Database.Beam.Sqlite (SqliteM, runBeamSqlite)
import Database.SQLite.Simple qualified as Sqlite
import Lens.Family2 ((^.))
import Proto.Island.V1.Island qualified as Wire

data MemberT f = MemberT
  { publicKey :: C f T.Text
  , name :: C f T.Text
  , address :: C f T.Text
  , hubKey :: C f T.Text
  , edgeKey :: C f T.Text
  , edgeBase :: C f T.Text
  , joined :: C f Int64
  , rejoined :: C f Int64
  }
  deriving stock (Generic)
  deriving anyclass (Beamable)

instance Table MemberT where
  newtype PrimaryKey MemberT f = MemberKey (C f T.Text)
    deriving stock (Generic)
    deriving anyclass (Beamable)
  primaryKey member = MemberKey member.publicKey

data RosterT f = RosterT
  { version :: C f Int64
  , signed :: C f ByteString.ByteString
  }
  deriving stock (Generic)
  deriving anyclass (Beamable)

instance Table RosterT where
  newtype PrimaryKey RosterT f = RosterKey (C f Int64)
    deriving stock (Generic)
    deriving anyclass (Beamable)
  primaryKey row = RosterKey row.version

data LockOfferT f = LockOfferT
  { fingerprint :: C f ByteString.ByteString
  , offered :: C f ByteString.ByteString
  }
  deriving stock (Generic)
  deriving anyclass (Beamable)

instance Table LockOfferT where
  newtype PrimaryKey LockOfferT f = LockOfferKey (C f ByteString.ByteString)
    deriving stock (Generic)
    deriving anyclass (Beamable)
  primaryKey row = LockOfferKey row.fingerprint

data NetworkT f = NetworkT
  { digest :: C f ByteString.ByteString
  , network :: C f ByteString.ByteString
  , first :: C f Bool
  }
  deriving stock (Generic)
  deriving anyclass (Beamable)

instance Table NetworkT where
  newtype PrimaryKey NetworkT f = NetworkKey (C f ByteString.ByteString)
    deriving stock (Generic)
    deriving anyclass (Beamable)
  primaryKey row = NetworkKey row.digest

data IslandDb f = IslandDb
  { members :: f (TableEntity MemberT)
  , rosters :: f (TableEntity RosterT)
  , lockOffers :: f (TableEntity LockOfferT)
  , networks :: f (TableEntity NetworkT)
  }
  deriving stock (Generic)
  deriving anyclass (Database be)

islandDb :: DatabaseSettings be IslandDb
islandDb =
  defaultDbSettings
    `withDbModification` IslandDb
      { members =
          setEntityName "members"
            <> modifyTableFields
              MemberT
                { publicKey = fieldNamed "public_key"
                , name = fieldNamed "name"
                , address = fieldNamed "address"
                , hubKey = fieldNamed "hub_key"
                , edgeKey = fieldNamed "edge_key"
                , edgeBase = fieldNamed "edge_base"
                , joined = fieldNamed "joined"
                , rejoined = fieldNamed "rejoined"
                }
      , rosters = setEntityName "rosters" <> modifyTableFields RosterT{version = fieldNamed "version", signed = fieldNamed "signed"}
      , lockOffers = setEntityName "lock_offers" <> modifyTableFields LockOfferT{fingerprint = fieldNamed "fingerprint", offered = fieldNamed "offered"}
      , networks = setEntityName "networks" <> modifyTableFields NetworkT{digest = fieldNamed "digest", network = fieldNamed "network", first = fieldNamed "first"}
      }

data Stored = Stored
  { publicKey :: T.Text
  , name :: T.Text
  , address :: T.Text
  , hubKey :: T.Text
  , edgeKey :: T.Text
  , edgeBase :: T.Text
  , joined :: Integer
  , rejoined :: Integer
  }
  deriving stock (Eq, Show)

data Store = Store
  { everyone :: IO [Stored]
  , admit :: Stored -> IO ()
  , forget :: T.Text -> IO ()
  , rekeyEdge :: T.Text -> T.Text -> IO ()
  , rejoin :: T.Text -> Integer -> IO ()
  , latestRoster :: IO (Maybe ByteString.ByteString)
  , earliestRoster :: IO (Maybe Word64)
  , rostersAfter :: Word64 -> IO [ByteString.ByteString]
  , keepRoster :: Word64 -> ByteString.ByteString -> IO ()
  , offeredLocks :: IO [ByteString.ByteString]
  , offerLock :: ByteString.ByteString -> ByteString.ByteString -> IO ()
  , networkBy :: ByteString.ByteString -> IO (Maybe ByteString.ByteString)
  , firstNetwork :: IO (Maybe ByteString.ByteString)
  , keepNetwork :: Bool -> ByteString.ByteString -> ByteString.ByteString -> IO ()
  }

class HasStore env where
  store :: env -> Store

openStore :: FilePath -> IO Store
openStore path = do
  connection <- Sqlite.open path
  Sqlite.execute_ connection "PRAGMA secure_delete = ON"
  Sqlite.execute_
    connection
    "CREATE TABLE IF NOT EXISTS members (public_key TEXT PRIMARY KEY, name TEXT NOT NULL, address TEXT NOT NULL UNIQUE, hub_key TEXT NOT NULL, edge_key TEXT NOT NULL, edge_base TEXT NOT NULL, joined INTEGER NOT NULL)"
  columns <- Sqlite.query_ connection "SELECT name FROM pragma_table_info('members')" :: IO [Sqlite.Only T.Text]
  unless (Sqlite.Only "edge_base" `elem` columns) do
    Sqlite.execute_ connection "ALTER TABLE members ADD COLUMN edge_base TEXT NOT NULL DEFAULT ''"
    Sqlite.execute_ connection "UPDATE members SET edge_base = edge_key"
  Sqlite.execute_ connection "UPDATE members SET hub_key = '' WHERE hub_key <> ''"
  when (Sqlite.Only "access" `elem` columns) $ Sqlite.withTransaction connection do
    Sqlite.execute_ connection "CREATE TABLE members_next (public_key TEXT PRIMARY KEY, name TEXT NOT NULL, address TEXT NOT NULL UNIQUE, hub_key TEXT NOT NULL, edge_key TEXT NOT NULL, edge_base TEXT NOT NULL, joined INTEGER NOT NULL)"
    Sqlite.execute_ connection "INSERT INTO members_next SELECT public_key, name, address, hub_key, edge_key, edge_base, joined FROM members"
    Sqlite.execute_ connection "DROP TABLE members"
    Sqlite.execute_ connection "ALTER TABLE members_next RENAME TO members"
  settled <- Sqlite.query_ connection "SELECT name FROM pragma_table_info('members')" :: IO [Sqlite.Only T.Text]
  unless (Sqlite.Only "rejoined" `elem` settled) do
    Sqlite.execute_ connection "ALTER TABLE members ADD COLUMN rejoined INTEGER NOT NULL DEFAULT 0"
  Sqlite.execute_
    connection
    "DROP TABLE IF EXISTS pairs"
  Sqlite.execute_ connection "CREATE TABLE IF NOT EXISTS rosters (version INTEGER PRIMARY KEY, signed BLOB NOT NULL)"
  single <- Sqlite.query_ connection "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'roster'" :: IO [Sqlite.Only T.Text]
  unless (null single) $ Sqlite.withTransaction connection do
    kept <- Sqlite.query_ connection "SELECT signed FROM roster" :: IO [Sqlite.Only ByteString.ByteString]
    for_ kept \(Sqlite.Only bytes) -> for_ (versionOf bytes) \version ->
      Sqlite.execute connection "INSERT OR IGNORE INTO rosters (version, signed) VALUES (?, ?)" (fromIntegral version :: Int64, bytes)
    Sqlite.execute_ connection "DROP TABLE roster"
  Sqlite.execute_ connection "CREATE TABLE IF NOT EXISTS lock_offers (fingerprint BLOB PRIMARY KEY, offered BLOB NOT NULL)"
  Sqlite.execute_ connection "CREATE TABLE IF NOT EXISTS networks (digest BLOB PRIMARY KEY, network BLOB NOT NULL, first BOOLEAN NOT NULL)"
  pure
    Store
      { everyone = fmap fromRow <$> beam connection (runSelectReturningList (select (all_ islandDb.members)))
      , admit = \stored -> beam connection (runInsert (insert islandDb.members (insertValues [toRow stored])))
      , forget = \key -> beam connection (runDelete (delete islandDb.members (\member -> member.publicKey ==. val_ key)))
      , rekeyEdge = \member key -> beam connection (runUpdate (update islandDb.members (\row -> row.edgeKey <-. val_ key) (\row -> row.publicKey ==. val_ member)))
      , rejoin = \member issued -> beam connection (runUpdate (update islandDb.members (\row -> mconcat [row.edgeKey <-. current_ row.edgeBase, row.rejoined <-. val_ (fromIntegral issued)]) (\row -> row.publicKey ==. val_ member)))
      , latestRoster = fmap (.signed) <$> beam connection (runSelectReturningOne (select (limit_ 1 (orderBy_ (desc_ . (.version)) (all_ islandDb.rosters)))))
      , earliestRoster = fmap fromIntegral <$> beam connection (runSelectReturningOne (select (limit_ 1 (orderBy_ asc_ (fmap (.version) (all_ islandDb.rosters))))))
      , rostersAfter = \after -> fmap (.signed) <$> beam connection (runSelectReturningList (select (limit_ 64 (orderBy_ (asc_ . (.version)) (filter_ (\row -> row.version >. val_ (fromIntegral after)) (all_ islandDb.rosters))))))
      , keepRoster = \at bytes -> beam connection do
          runDelete (delete islandDb.rosters (\row -> row.version ==. val_ (fromIntegral at)))
          runInsert (insert islandDb.rosters (insertValues [RosterT{version = fromIntegral at, signed = bytes}]))
      , offeredLocks = fmap (.offered) <$> beam connection (runSelectReturningList (select (all_ islandDb.lockOffers)))
      , offerLock = \marked bytes -> beam connection do
          runDelete (delete islandDb.lockOffers (\row -> row.fingerprint ==. val_ marked))
          runInsert (insert islandDb.lockOffers (insertValues [LockOfferT{fingerprint = marked, offered = bytes}]))
      , networkBy = \wanted -> fmap (.network) <$> beam connection (runSelectReturningOne (lookup_ islandDb.networks (NetworkKey wanted)))
      , firstNetwork = fmap (.network) <$> beam connection (runSelectReturningOne (select (filter_ (.first) (all_ islandDb.networks))))
      , keepNetwork = \isFirst digest bytes -> beam connection do
          known <- runSelectReturningOne (lookup_ islandDb.networks (NetworkKey digest))
          case known of
            Just _ -> pure ()
            Nothing -> runInsert (insert islandDb.networks (insertValues [NetworkT{digest, network = bytes, first = isFirst}]))
      }

beam :: Sqlite.Connection -> SqliteM a -> IO a
beam = runBeamSqlite

versionOf :: ByteString.ByteString -> Maybe Word64
versionOf bytes = do
  signed <- eitherToMaybe (decodeMessage bytes) :: Maybe Wire.SignedRoster
  roster <- eitherToMaybe (decodeMessage (signed ^. #roster)) :: Maybe Wire.Roster
  pure (roster ^. #version)

fromRow :: MemberT Identity -> Stored
fromRow row =
  Stored
    { publicKey = row.publicKey
    , name = row.name
    , address = row.address
    , hubKey = row.hubKey
    , edgeKey = row.edgeKey
    , edgeBase = row.edgeBase
    , joined = fromIntegral row.joined
    , rejoined = fromIntegral row.rejoined
    }

toRow :: Stored -> MemberT Identity
toRow stored =
  MemberT
    { publicKey = stored.publicKey
    , name = stored.name
    , address = stored.address
    , hubKey = stored.hubKey
    , edgeKey = stored.edgeKey
    , edgeBase = stored.edgeBase
    , joined = fromIntegral stored.joined
    , rejoined = fromIntegral stored.rejoined
    }
