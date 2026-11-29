module Main (main) where

import Island.Server.Cli.Member qualified as Member
import System.IO (hSetEncoding, stderr, stdout, utf8)

main :: IO ()
main = hSetEncoding stdout utf8 >> hSetEncoding stderr utf8 >> Member.main
