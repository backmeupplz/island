module Island.Core.Invite
  ( Invitation (..)
  , Invitations
  , Attempt (..)
  , EnrolError (..)
  , lifetime
  , pinAttempts
  , open
  , redeem
  , sweep
  , pinIsFree
  , validPin
  ) where

import Data.Char (isDigit)
import Data.List (find)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text qualified as T

data Invitation = Invitation
  { code :: T.Text
  , pin :: Maybe T.Text
  , expires :: Integer
  , wrongPins :: Int
  , address :: Maybe T.Text
  }
  deriving stock (Eq, Show)

type Invitations = Map.Map T.Text Invitation

data Attempt = ByCode T.Text | ByPin T.Text
  deriving stock (Eq, Show)

data EnrolError
  = UnknownInvitation
  | WrongPin
  deriving stock (Eq, Show, Enum, Bounded)

lifetime :: Integer
lifetime = 600

pinAttempts :: Int
pinAttempts = 5

validPin :: T.Text -> Bool
validPin pin = T.length pin == 4 && T.all isDigit pin

pinIsFree :: T.Text -> Invitations -> Bool
pinIsFree pin = all (\invitation -> invitation.pin /= Just pin)

open :: Integer -> T.Text -> Maybe T.Text -> Maybe T.Text -> Invitations -> (Invitation, Invitations)
open now code pin address invitations = (invitation, Map.insert code invitation invitations)
 where
  invitation = Invitation{code, pin, expires = now + lifetime, wrongPins = 0, address}

sweep :: Integer -> Invitations -> Invitations
sweep now = Map.filter (\invitation -> invitation.expires > now && invitation.wrongPins < pinAttempts)

redeem :: Integer -> Attempt -> Invitations -> (Either EnrolError Invitation, Invitations)
redeem now attempt invitations = case attempt of
  ByCode code -> case Map.lookup code live of
    Just invitation -> (Right invitation, Map.delete code live)
    Nothing -> (Left UnknownInvitation, live)
  ByPin pin -> case find (\invitation -> invitation.pin == Just pin) live of
    Just invitation | validPin pin -> (Right invitation, Map.delete invitation.code live)
    _
      | not (any (\invitation -> isJust invitation.pin) live) -> (Left UnknownInvitation, live)
      | otherwise -> (Left WrongPin, sweep now (Map.map charge live))
 where
  live = sweep now invitations
  charge invitation = if isJust invitation.pin then invitation{wrongPins = invitation.wrongPins + 1} else invitation
