module Island.Core.Authority
  ( Caller (..)
  , Need (..)
  , Denied (..)
  , authorize
  ) where

data Caller
  = Local
  | Hub
  | Fixed
  | Approved
  | Waiting
  | Stranger
  deriving stock (Eq, Show)

data Need
  = AnyEnrolled
  | ApprovedOnly
  | HubOnly
  | LocalOnly
  deriving stock (Eq, Show, Enum, Bounded)

data Denied = Denied
  deriving stock (Eq, Show)

authorize :: Need -> Caller -> Either Denied ()
authorize need caller = if allowed then Right () else Left Denied
 where
  allowed = case (need, caller) of
    (_, Stranger) -> False
    (LocalOnly, Local) -> True
    (LocalOnly, _) -> False
    (HubOnly, Hub) -> True
    (HubOnly, _) -> False
    (_, Local) -> True
    (ApprovedOnly, Approved) -> True
    (ApprovedOnly, _) -> False
    (AnyEnrolled, Approved) -> True
    (AnyEnrolled, Waiting) -> True
    (AnyEnrolled, _) -> False
