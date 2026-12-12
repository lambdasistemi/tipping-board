module Main (main) where

import Options.Applicative
    ( customExecParser
    , helper
    , info
    , prefs
    , progDesc
    , showHelpOnEmpty
    , (<**>)
    )
import TipBoard.Command (run)
import TipBoard.Options (commandParser)

main :: IO ()
main =
    customExecParser
        (prefs showHelpOnEmpty)
        (info (commandParser <**> helper) (progDesc "the tip board"))
        >>= run
