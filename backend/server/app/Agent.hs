module Main (main) where

import Island.Server.Cli.Agent qualified as Agent
import System.IO (hSetEncoding, stderr, stdout, utf8)

main :: IO ()
main = hSetEncoding stdout utf8 >> hSetEncoding stderr utf8 >> Agent.main
