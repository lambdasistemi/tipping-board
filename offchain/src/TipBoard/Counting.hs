module TipBoard.Counting
    ( Content (..)
    , Tip (..)
    , countTips
    , tipContentOf
    , holdsUnits
    ) where

import Cardano.Ledger.Address (Addr)
import Cardano.Ledger.Api.Scripts.Data
    ( Data (..)
    , Datum (..)
    , binaryDataToData
    )
import Cardano.Ledger.Api.Tx.Out
    ( TxOut
    , addrTxOutL
    , datumTxOutL
    , valueTxOutL
    )
import Cardano.Ledger.Conway (ConwayEra)
import Cardano.Ledger.Mary.Value
    ( AssetName
    , MaryValue (..)
    , MultiAsset (..)
    , PolicyID
    )
import Cardano.Ledger.TxIn (TxIn)
import Data.ByteString (ByteString)
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Lens.Micro ((^.))
import PlutusCore.Data qualified as Plutus

data Content
    = ContentBytes ByteString
    | ContentOther Plutus.Data
    deriving stock (Eq, Show)

data Tip = Tip
    { tipOutput :: TxIn
    , tipHolder :: Addr
    , tipContent :: Content
    }
    deriving stock (Eq, Show)

holdsUnits :: PolicyID -> AssetName -> TxOut ConwayEra -> Integer
holdsUnits policy name output =
    let MaryValue _ (MultiAsset assets) = output ^. valueTxOutL
    in  fromMaybe 0 (Map.lookup policy assets >>= Map.lookup name)

tipContentOf :: TxOut ConwayEra -> Maybe Content
tipContentOf output = case output ^. datumTxOutL of
    Datum binary ->
        let Data datum = binaryDataToData binary
        in  Just $ case datum of
                Plutus.B bytes -> ContentBytes bytes
                other -> ContentOther other
    _ -> Nothing

countTips
    :: PolicyID
    -> AssetName
    -> [(TxIn, TxOut ConwayEra)]
    -> [Tip]
countTips policy name outputs =
    sortOn
        tipOutput
        [ Tip reference (output ^. addrTxOutL) content
        | (reference, output) <- outputs
        , holdsUnits policy name output >= 1
        , Just content <- [tipContentOf output]
        ]
