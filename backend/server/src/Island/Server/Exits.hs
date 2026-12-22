module Island.Server.Exits
  ( carriedExit
  , checkExits
  ) where

import Control.Applicative ((<|>))
import Control.Monad (when)
import Data.Foldable (find, for_)
import Data.Maybe (isNothing, listToMaybe)
import Data.Text qualified as T
import Island.Core.Address (parseAddress)
import Island.Server.Config (Exit (..))

{- | The one exit the hub at this address forwards to, since WireGuard gives a prefix to one peer of an interface: its own
when it offers one, otherwise the first machine in the operator's list.
-}
carriedExit :: T.Text -> [Exit] -> Maybe Exit
carriedExit hub exits = find (\exit -> exit.address == hub) exits <|> listToMaybe exits

-- | Only the hub and the machines it declares can be exits, by these addresses, and never the edge.
checkExits :: [T.Text] -> T.Text -> [Exit] -> Either T.Text ()
checkExits declared edge exits = for_ exits \exit -> do
  when (exit.address == edge || exit.address `notElem` declared) (Left ("the exit " <> exit.name <> " at " <> exit.address <> " is neither the hub nor a machine it declares"))
  when (any (isNothing . parseAddress) exit.resolver) (Left ("the resolver of the exit " <> exit.name <> " is not an IPv4 address"))
