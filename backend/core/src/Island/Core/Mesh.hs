module Island.Core.Mesh
  ( label
  , namesOf
  , freshFor
  , fresh
  , direct
  , pairOf
  , pairAllowed
  , partners
  ) where

import Data.Char (isAsciiLower, isDigit, toLower)
import Data.Containers.ListUtils (nubOrdOn)
import Data.Set qualified as Set
import Data.Text qualified as T

label :: T.Text -> Maybe T.Text
label name = if T.null slug then Nothing else Just slug
 where
  slug = T.take 63 (T.dropAround (== '-') (collapse (T.map allowed (T.map toLower name))))
  allowed character = if isAsciiLower character || isDigit character then character else '-'
  collapse = T.intercalate "-" . filter (not . T.null) . T.splitOn "-"

namesOf :: [(T.Text, T.Text)] -> [(T.Text, T.Text)] -> [(T.Text, T.Text)]
namesOf members services = filter ((`notElem` fmap fst served) . fst) members <> served
 where
  served = nubOrdOn fst [(labelled, address) | (name, address) <- services, Just labelled <- [label name]]

freshFor :: Integer
freshFor = 180

fresh :: Integer -> Integer -> Bool
fresh now handshake = handshake > 0 && now - handshake < freshFor

direct :: Integer -> [(T.Text, Integer)] -> Set.Set T.Text
direct now handshakes = Set.fromList [key | (key, handshake) <- handshakes, fresh now handshake]

pairOf :: T.Text -> T.Text -> (T.Text, T.Text)
pairOf a b = (min a b, max a b)

pairAllowed :: T.Text -> Set.Set T.Text -> T.Text -> T.Text -> Bool
pairAllowed hub limited from to =
  from == hub || to == hub || not (Set.member from limited || Set.member to limited)

partners :: T.Text -> Set.Set T.Text -> T.Text -> (a -> T.Text) -> [a] -> [a]
partners hub limited me keyOf = filter \other -> keyOf other == me || pairAllowed hub limited me (keyOf other)
