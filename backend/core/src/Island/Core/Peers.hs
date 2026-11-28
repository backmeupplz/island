module Island.Core.Peers
  ( Wanted (..)
  , Plan (..)
  , plan
  ) where

import Data.Set qualified as Set
import Data.Text qualified as T
import Island.Core.Dump (PeerState (..))

data Wanted = Wanted
  { publicKey :: T.Text
  , address :: T.Text
  , presharedKey :: T.Text
  }
  deriving stock (Eq, Ord, Show)

data Plan = Plan
  { set :: [Wanted]
  , remove :: [T.Text]
  }
  deriving stock (Eq, Show)

plan :: Set.Set T.Text -> [Wanted] -> [PeerState] -> Plan
plan fixed wanted actual =
  Plan
    { set = wanted
    , remove =
        [ state.publicKey
        | state <- actual
        , state.publicKey `Set.notMember` fixed
        , state.publicKey `Set.notMember` keep
        ]
    }
 where
  keep = Set.fromList (fmap (.publicKey) wanted)
