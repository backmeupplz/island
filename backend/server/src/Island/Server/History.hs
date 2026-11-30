module Island.Server.History
  ( historyAfter
  , historyBefore
  , keepHistory
  ) where

import Control.Exception (IOException, try)
import Data.ByteString qualified as ByteString
import Data.Either (fromRight, rights)
import Data.List (sort, sortOn)
import Data.Ord (Down (..))
import Data.ProtoLens (decodeMessage, encodeMessage)
import Data.Word (Word64)
import Island.Core.Roster (Roster (..))
import Island.Server.Config (Agent (..))
import Island.Server.Hub (Hub (..))
import Island.Server.Pairs (durably)
import Island.Server.Roster (Verified (..))
import Proto.Island.V1.Island qualified as Wire
import System.Directory (createDirectoryIfMissing, listDirectory)
import System.FilePath ((</>))
import Text.Read (readMaybe)

historyDir :: Hub -> FilePath
historyDir hub = hub.config.state </> "rosters"

historyAfter :: Hub -> Word64 -> IO [Wire.SignedRoster]
historyAfter hub after = do
  names <- fromRight [] <$> try @IOException (listDirectory (historyDir hub))
  let versions = take 64 (sort [version | name <- names, Just version <- [readMaybe name], version > after])
  rights <$> traverse (\version -> decodeMessage <$> ByteString.readFile (historyDir hub </> show version)) versions

historyBefore :: Hub -> Word64 -> IO [Wire.SignedRoster]
historyBefore hub before = do
  names <- fromRight [] <$> try @IOException (listDirectory (historyDir hub))
  let versions = sortOn Down [version | name <- names, Just version <- [readMaybe name], version < before]
  rights <$> traverse (\version -> decodeMessage <$> ByteString.readFile (historyDir hub </> show version)) versions

keepHistory :: Hub -> Verified -> IO ()
keepHistory hub verified = do
  createDirectoryIfMissing True (historyDir hub)
  durably (historyDir hub </> show verified.roster.version) (encodeMessage verified.signed)
