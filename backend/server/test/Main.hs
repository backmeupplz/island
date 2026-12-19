module Main (main) where

import Candidates (candidateTests)
import Descriptor (networkTests)
import Drained (drainTests)
import Hedgehog (checkParallel, checkSequential)
import Hedgehog.Main (defaultMain)
import Server (serverTests)
import Watching (watchingTests)

main :: IO ()
main = defaultMain ((checkParallel <$> [serverTests, networkTests, candidateTests, drainTests]) <> [checkSequential watchingTests])
