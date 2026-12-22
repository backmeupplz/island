module Island.Core.Names
  ( boundTo
  , renewAt
  ) where

import Data.Containers.ListUtils (nubOrdOn)
import Data.Text qualified as T
import Island.Core.Mesh (namesOf)
import Island.Core.Ssh (Fleet (..), Holder (..), holders)

-- | The names the hub has certified for a caller at this address: its services' and its own, each of one address alone.
boundTo :: Fleet -> [(T.Text, T.Text)] -> T.Text -> [T.Text]
boundTo fleet services address = [name <> "." <> T.toLower fleet.domain | (name, at) <- nubOrdOn fst named, at == address]
 where
  named = namesOf [(holder.name, holder.address) | holder <- holders fleet] services

-- | When a certificate valid between these is renewed: with a third of its lifetime left.
renewAt :: (Integer, Integer) -> Integer
renewAt (after, before) = before - floor (toRational (before - after) / 3)
