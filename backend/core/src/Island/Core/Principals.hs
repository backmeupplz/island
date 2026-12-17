module Island.Core.Principals
  ( Access (..)
  , AccessError (..)
  , renderPrincipals
  , renderAccess
  , knownHostsLine
  , machineConfig
  , safeUser
  ) where

import Data.Aeson (FromJSON, ToJSON)
import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.Text qualified as T
import GHC.Generics (Generic, Generically (..))

data Access = Access
  { principal :: T.Text
  , command :: Maybe T.Text
  , from :: Maybe [T.Text]
  }
  deriving stock (Eq, Show, Generic)
  deriving (FromJSON, ToJSON) via Generically Access

data AccessError
  = UnsafePrincipal T.Text
  | UnsafeCommand T.Text
  | UnsafePattern T.Text
  deriving stock (Eq, Show)

renderPrincipals :: [Access] -> Either AccessError T.Text
renderPrincipals = fmap T.concat . traverse (fmap (<> "\n") . renderAccess)

renderAccess :: Access -> Either AccessError T.Text
renderAccess access = do
  principal <- checked UnsafePrincipal principalCharacter access.principal
  command <- traverse quoted access.command
  patterns <- traverse (checked UnsafePattern patternCharacter) (concat access.from)
  let options = ["command=\"" <> escaped <> "\"" | Just escaped <- [command]] <> ["from=\"" <> T.intercalate "," patterns <> "\"" | not (null patterns)]
  pure (if null options then principal else T.intercalate "," options <> " " <> principal)
 where
  quoted command
    | T.null command || T.any (\character -> character < ' ' || character == '\DEL') command || "\\" `T.isSuffixOf` command = Left (UnsafeCommand command)
    | otherwise = Right (T.replace "\"" "\\\"" command)

checked :: (T.Text -> AccessError) -> (Char -> Bool) -> T.Text -> Either AccessError T.Text
checked refusal allowed text
  | T.null text || T.isPrefixOf "#" text || not (T.all allowed text) = Left (refusal text)
  | otherwise = Right text

principalCharacter :: Char -> Bool
principalCharacter character = isAsciiLower character || isAsciiUpper character || isDigit character || T.elem character "._@-"

patternCharacter :: Char -> Bool
patternCharacter character = principalCharacter character || T.elem character ":/*?!"

safeUser :: T.Text -> Bool
safeUser user = case T.uncons user of
  Just (first, rest) -> (isAsciiLower first || first == '_') && T.length user <= 32 && T.all (\character -> isAsciiLower character || isDigit character || T.elem character "_-") rest
  Nothing -> False

knownHostsLine :: [T.Text] -> T.Text -> T.Text
knownHostsLine hosts authority = "@cert-authority " <> T.intercalate "," hosts <> " " <> authority <> "\n"

machineConfig :: FilePath -> [T.Text] -> [T.Text] -> T.Text
machineConfig state hosts users
  | null hosts = ""
  | otherwise =
      T.unlines
        ( [ "Match host " <> matched
          , "  GlobalKnownHostsFile /etc/ssh/ssh_known_hosts " <> T.pack state <> "/known_hosts"
          , "  RevokedHostKeys " <> T.pack state <> "/revoked.krl"
          ]
            <> concat
              [ [ "Match localuser " <> user <> " host " <> matched
                , "  IdentityFile " <> T.pack state <> "/users/" <> user <> "/id_ed25519"
                , "  CertificateFile " <> T.pack state <> "/users/" <> user <> "/id_ed25519-cert.pub"
                ]
              | user <- users
              ]
            <> ["Match all"]
        )
 where
  matched = T.intercalate "," hosts
