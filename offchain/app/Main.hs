module Main (main) where

import OptEnvConf (runParser)
import TipBoard.Command (run)
import TipBoard.Identity (boardVersion)
import TipBoard.Options (boardSummary, commandParser)

main :: IO ()
main = runParser boardVersion boardSummary commandParser >>= run
