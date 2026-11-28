module Island.Server.Trust
  ( hubTrust
  , trustOf
  ) where

import Data.Maybe (fromMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Address (Address (..), Pool (..), parseAddress)
import Island.Core.Roster (Policy (..))
import Island.Server.Config (Agent (..), Machine (..), Range (..), Trusting (..))
import Island.Server.Roster (Trust (..), digestOf, lockKeyOf)

hubTrust :: Agent -> T.Text -> Trust
hubTrust config own =
  Trust
    { policy =
        Policy
          { pool = Pool{first = address config.pool.first, last = address config.pool.last}
          , reservedKeys = Set.fromList (own : fmap (.publicKey) config.machines)
          , reservedAddresses = Set.fromList (config.hubAddress : fmap (.address) config.machines)
          , minVersion = sum config.minRosterVersion
          , pinnedDigest = digestOf config.rosterDigest
          }
    , genesis = mapMaybe lockKeyOf config.lockKeys
    }
 where
  address = fromMaybe (Address 0) . parseAddress

trustOf :: Trusting -> Trust
trustOf trusting =
  Trust
    { policy =
        Policy
          { pool = Pool{first = address trusting.pool.first, last = address trusting.pool.last}
          , reservedKeys = Set.fromList trusting.reservedKeys
          , reservedAddresses = Set.fromList trusting.reservedAddresses
          , minVersion = sum trusting.minRosterVersion
          , pinnedDigest = digestOf trusting.rosterDigest
          }
    , genesis = mapMaybe lockKeyOf trusting.lockKeys
    }
 where
  address = fromMaybe (Address 0) . parseAddress
