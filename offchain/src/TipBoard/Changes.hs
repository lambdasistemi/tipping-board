module TipBoard.Changes
    ( Kind (..)
    , Change (..)
    , classifyTransaction
    , changesAfter
    , changesWith
    , renderKind
    ) where

import Cardano.Ledger.Address (Addr)
import Cardano.Ledger.Api.Tx (bodyTxL)
import Cardano.Ledger.Api.Tx.Body (mintTxBodyL)
import Cardano.Ledger.Mary.Value
    ( AssetName
    , MultiAsset (..)
    , PolicyID
    )
import Cardano.Ledger.TxIn (TxId)
import Control.Exception (throwIO)
import Control.Monad (when)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Word (Word64)
import Lens.Micro ((^.))
import Singular.Registry.Evidence (NoWitness)
import Singular.Registry.LedgerProvider
    ( Asset
    , HistoricalTransaction (..)
    , HistoryBlock (..)
    , HistoryFailure
    , HistoryRange (..)
    , HistoryStream (..)
    , Session (..)
    )
import TipBoard.Counting
    ( Content
    , Tip (..)
    , countTips
    )

data Kind
    = Posted
    | Edited
    | HandedOver
    | Burned
    | Altered
    | Reshaped
    deriving stock (Eq, Show)

data Change = Change
    { changeHeight :: Word64
    , changeTransaction :: TxId
    , changeKind :: Kind
    , changeHolder :: Addr
    , changeContent :: Content
    }
    deriving stock (Eq, Show)

renderKind :: Kind -> String
renderKind = \case
    Posted -> "post"
    Edited -> "edit"
    HandedOver -> "hand-over"
    Burned -> "burn"
    Altered -> "edit-and-hand-over"
    Reshaped -> "other"

classifyTransaction
    :: PolicyID
    -> AssetName
    -> Word64
    -> HistoricalTransaction
    -> [Change]
classifyTransaction policy name height transaction
    | not (scriptValid transaction) = []
    | otherwise = paired <> posted <> burned <> reshaped
  where
    MultiAsset mints = historicalTx transaction ^. bodyTxL . mintTxBodyL
    minted =
        fromMaybe 0 (Map.lookup policy mints >>= Map.lookup name)
    spent = countTips policy name (spentOutputs transaction)
    created = countTips policy name (createdOutputs transaction)
    pairs = zip spent created
    extraCreated = drop (length pairs) created
    extraSpent = drop (length pairs) spent
    postedCount = fromInteger (max 0 minted)
    burnedCount = fromInteger (max 0 (negate minted))
    change kind tip =
        Change
            height
            (historicalId transaction)
            kind
            (tipHolder tip)
            (tipContent tip)
    paired =
        [ change kind after
        | (before, after) <- pairs
        , Just kind <- [movement before after]
        ]
    posted = [change Posted tip | tip <- take postedCount extraCreated]
    burned = [change Burned tip | tip <- take burnedCount extraSpent]
    reshaped =
        [change Reshaped tip | tip <- drop postedCount extraCreated]
            <> [change Reshaped tip | tip <- drop burnedCount extraSpent]
    movement before after =
        case ( tipHolder before /= tipHolder after
             , tipContent before /= tipContent after
             ) of
            (False, False) -> Nothing
            (True, False) -> Just HandedOver
            (False, True) -> Just Edited
            (True, True) -> Just Altered

changesAfter
    :: Session NoWitness IO
    -> PolicyID
    -> AssetName
    -> Word64
    -> IO [Change]
changesAfter session = changesWith (history session)

changesWith
    :: ( Asset
         -> HistoryRange
         -> IO (Either HistoryFailure (HistoryStream IO))
       )
    -> PolicyID
    -> AssetName
    -> Word64
    -> IO [Change]
changesWith readHistory policy name height = do
    when (height == maxBound) $
        throwIO (userError "no block can follow that height")
    opened <-
        readHistory
            (policy, name)
            HistoryRange{fromHeight = Just (height + 1), throughHeight = Nothing}
    case opened of
        Left failure -> throwIO failure
        Right stream -> collect stream
  where
    collect stream = do
        next <- nextBlock stream
        case next of
            Left failure -> throwIO failure
            Right Nothing -> pure []
            Right (Just (block, rest)) ->
                let here =
                        concatMap
                            (classifyTransaction policy name (blockHeight block))
                            (blockTransactions block)
                in  (here <>) <$> collect rest
