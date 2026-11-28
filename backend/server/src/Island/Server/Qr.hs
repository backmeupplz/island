module Island.Server.Qr
  ( terminalQr
  ) where

import Codec.QRCode (ErrorLevel (..), TextEncoding (..), defaultQRCodeOptions, encodeText, toMatrix)
import Data.Text qualified as T

terminalQr :: T.Text -> Maybe T.Text
terminalQr text = do
  image <- encodeText (defaultQRCodeOptions M) Iso8859_1OrUtf8WithoutECI text
  let modules = toMatrix True False image :: [[Bool]]
      width = maybe 0 length (headMaybe modules) + 2 * quiet
      blank = replicate width False
      padded = replicate quiet blank <> fmap (\row -> replicate quiet False <> row <> replicate quiet False) modules <> replicate (quiet + 1) blank
  pure (T.unlines (fmap line (pairs padded)))
 where
  quiet = 2
  headMaybe = \case
    first : _ -> Just first
    [] -> Nothing
  pairs = \case
    top : bottom : rest -> (top, bottom) : pairs rest
    _ -> []
  line (top, bottom) = "\ESC[30;107m" <> T.pack (zipWith cell top bottom) <> "\ESC[0m"
  cell top bottom = case (top, bottom) of
    (True, True) -> '█'
    (True, False) -> '▀'
    (False, True) -> '▄'
    (False, False) -> ' '
