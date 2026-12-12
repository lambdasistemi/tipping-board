module TipBoard.Read (readTips) where

import Cardano.Ledger.Mary.Value (AssetName)
import Control.Exception (throwIO)
import Singular.Registry.Evidence (Evidenced (..), NoWitness)
import Singular.Registry.LedgerProvider
    ( OutputQuery (..)
    , Session (..)
    )
import TipBoard.Counting (Tip, countTips)
import TipBoard.Policy (Policy (..))

readTips :: Session NoWitness IO -> Policy -> AssetName -> IO [Tip]
readTips session policy name = do
    answer <- outputs session (HoldingAsset (policyId policy, name))
    case answer of
        Left failure -> throwIO failure
        Right evidenced ->
            pure (countTips (policyId policy) name (value evidenced))
