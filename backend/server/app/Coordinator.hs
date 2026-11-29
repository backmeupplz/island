module Main (main) where

import Island.Server.Cli.Coordinator qualified as Coordinator
import System.IO (hSetEncoding, stderr, stdout, utf8)

main :: IO ()
main = hSetEncoding stdout utf8 >> hSetEncoding stderr utf8 >> Coordinator.main
