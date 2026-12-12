module TipBoard.Transaction
    ( Refusal (..)
    , renderRefusal
    , Built (..)
    , postTx
    , editTx
    , handOverTx
    , burnTx
    , underpaidMessage
    , requireTip
    ) where

import Cardano.Ledger.Address (Addr (..))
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
import Cardano.Ledger.Coin (Coin (..))
import Cardano.Ledger.Conway (ConwayEra)
import Cardano.Ledger.Credential
    ( Credential (..)
    , StakeReference (..)
    )
import Cardano.Ledger.Keys (KeyHash (..))
import Cardano.Ledger.Mary.Value
    ( AssetName
    , MaryValue (..)
    , MultiAsset (..)
    , PolicyID
    )
import Cardano.Ledger.TxIn (TxIn)
import Cardano.Tx.Build qualified as Tx
import Cardano.Tx.Ledger (ConwayTx)
import Control.Exception (throwIO)
import Control.Monad (forM_)
import Data.ByteString (ByteString)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as Text
import Lens.Micro ((^.))
import PlutusCore.Data qualified as Plutus
import PlutusTx.Builtins.Internal (BuiltinData (..))
import Singular.Registry.Evidence (Evidenced (..), NoWitness)
import Singular.Registry.LedgerProvider
    ( OutputQuery (..)
    , ReadFailure (..)
    , Session (..)
    )
import Singular.State.Assemble
    ( Payer (..)
    , PayerFault (..)
    , Program
    , assembleTransaction
    , findPayer
    , windowFromTip
    )
import TipBoard.Counting (holdsUnits)
import TipBoard.Policy (Policy (..))

newtype Refusal
    = Refused Text
    deriving stock (Eq, Show)

renderRefusal :: Refusal -> String
renderRefusal (Refused why) = Text.unpack why

data Built = Built
    { builtTransaction :: ConwayTx
    , builtSigner :: Addr
    , builtEffects :: [Text]
    }
    deriving stock (Show)

underpaidMessage :: Text
underpaidMessage = "the treasury donation is below the fee for the tips posted"

refuse :: Text -> IO (Either Refusal a)
refuse = pure . Left . Refused

unitRedeemer :: BuiltinData
unitRedeemer = BuiltinData (Plutus.Constr 0 [])

oneUnit :: PolicyID -> AssetName -> MaryValue
oneUnit policy name =
    MaryValue
        (Coin 0)
        (MultiAsset (Map.singleton policy (Map.singleton name 1)))

validForMilliseconds :: Integer -> Integer
validForMilliseconds = (* 1000)

payerOf
    :: Session NoWitness IO
    -> Addr
    -> IO (Either Refusal Payer)
payerOf session address = do
    found <- findPayer session address
    pure $ case found of
        Right payer -> Right payer
        Left NotAKey ->
            Left
                ( Refused
                    "the address is not held by a payment key: a script-held tip cannot be signed by this tool"
                )
        Left NoFunding ->
            Left
                ( Refused
                    "the address holds no ada-only output to pay the fee and secure the collateral"
                )

upperBound
    :: Session NoWitness IO
    -> Integer
    -> IO (Either Refusal (Tx.TxBuild q e ()))
upperBound session seconds = do
    window <- windowFromTip session (validForMilliseconds seconds)
    pure $ case window of
        Nothing -> Left (Refused "no validity interval at the tip is usable")
        Just (_, upper) -> Right (Tx.validTo upper)

postTx
    :: Session NoWitness IO
    -> Policy
    -> AssetName
    -> Addr
    -> [(Addr, ByteString)]
    -> Integer
    -> Integer
    -> IO (Either Refusal Built)
postTx session policy name poster outputs' donation seconds
    | null outputs' = refuse "nothing to post"
    | donation < policyFee policy * toInteger (length outputs') =
        refuse underpaidMessage
    | otherwise = do
        paying <- payerOf session poster
        bound <- upperBound session seconds
        case (paying, bound) of
            (Left refusal, _) -> pure (Left refusal)
            (_, Left refusal) -> pure (Left refusal)
            (Right payer, Right validity) -> do
                let pid = policyId policy
                    program :: Program ()
                    program = do
                        forM_ outputs' $ \(address, content) ->
                            Tx.payTo'
                                address
                                (oneUnit pid name)
                                (BuiltinData (Plutus.B content))
                        Tx.mint
                            pid
                            (Map.singleton name (toInteger (length outputs')))
                            unitRedeemer
                        Tx.attachScript (policyScript policy)
                        Tx.donateToTreasury (Coin donation)
                        validity
                        Tx.collateral (fst (payerFunding payer))
                        Tx.requireSignature (payerKey payer)
                built <-
                    assembleTransaction
                        session
                        [payerFunding payer]
                        []
                        poster
                        program
                pure $ case built of
                    Left failure -> Left (Refused (Text.pack (show failure)))
                    Right tx ->
                        Right
                            Built
                                { builtTransaction = tx
                                , builtSigner = enterprise poster
                                , builtEffects =
                                    [ "mints "
                                        <> Text.pack (show (length outputs'))
                                        <> " tip units"
                                    , "donates "
                                        <> Text.pack (show donation)
                                        <> " lovelace to the treasury"
                                    ]
                                }

enterprise :: Addr -> Addr
enterprise = \case
    Addr network credential _ -> Addr network credential StakeRefNull
    other -> other

tipOutputAt
    :: Session NoWitness IO
    -> TxIn
    -> IO (Either Refusal (TxOut ConwayEra))
tipOutputAt session reference = do
    answer <- outputs session (AtTxIn reference)
    case answer of
        Left (MissingOutput _) -> refuse "the tip output is not live"
        Left failure -> throwIO failure
        Right evidenced -> case value evidenced of
            [(_, output)] -> pure (Right output)
            _ -> refuse "the tip output is not live"

requireTip :: Policy -> TxOut ConwayEra -> Either Refusal ()
requireTip policy output
    | not holdsUnit =
        Left
            ( Refused
                "the output is not a tip of this fee: it holds no unit of the policy for this fee"
            )
    | isNothing (inlineDatum output) =
        Left (Refused "the output is not a tip: it carries no inline datum")
    | otherwise = Right ()
  where
    MultiAsset assets = tipAssets output
    holdsUnit =
        maybe
            False
            (any (> 0) . Map.elems)
            (Map.lookup (policyId policy) assets)

holderKey :: TxOut ConwayEra -> Either Refusal (KeyHash a)
holderKey output = case output ^. addrTxOutL of
    Addr _ (KeyHashObj (KeyHash key)) _ -> Right (KeyHash key)
    _ ->
        Left
            ( Refused
                "the tip is held at a script address: this tool cannot sign for it"
            )

inlineDatum :: TxOut ConwayEra -> Maybe Plutus.Data
inlineDatum output = case output ^. datumTxOutL of
    Datum binary -> let Data datum = binaryDataToData binary in Just datum
    _ -> Nothing

tipAssets :: TxOut ConwayEra -> MultiAsset
tipAssets output = let MaryValue _ assets = output ^. valueTxOutL in assets

spendTip
    :: Session NoWitness IO
    -> Policy
    -> Integer
    -> TxIn
    -> (TxOut ConwayEra -> Payer -> Program () -> Either Refusal (Program ()))
    -> Text
    -> IO (Either Refusal Built)
spendTip session policy seconds reference shape claim = do
    found <- tipOutputAt session reference
    case found of
        Left refusal -> pure (Left refusal)
        Right output -> case requireTip policy output *> holderKey output of
            Left refusal -> pure (Left refusal)
            Right _ -> do
                let holder = output ^. addrTxOutL
                paying <- payerOf session holder
                bound <- upperBound session seconds
                case (paying, bound) of
                    (Left refusal, _) -> pure (Left refusal)
                    (_, Left refusal) -> pure (Left refusal)
                    (Right payer, Right validity) ->
                        case shape output payer validity of
                            Left refusal -> pure (Left refusal)
                            Right program -> do
                                built <-
                                    assembleTransaction
                                        session
                                        [(reference, output), payerFunding payer]
                                        []
                                        holder
                                        program
                                pure $ case built of
                                    Left failure -> Left (Refused (Text.pack (show failure)))
                                    Right tx ->
                                        Right
                                            Built
                                                { builtTransaction = tx
                                                , builtSigner = enterprise holder
                                                , builtEffects = [claim]
                                                }

withCommon :: Payer -> Program () -> Program () -> Program ()
withCommon payer validity body = do
    body
    validity
    Tx.collateral (fst (payerFunding payer))
    Tx.requireSignature (payerKey payer)

editTx
    :: Session NoWitness IO
    -> Policy
    -> Integer
    -> TxIn
    -> ByteString
    -> IO (Either Refusal Built)
editTx session policy seconds reference content =
    spendTip
        session
        policy
        seconds
        reference
        ( \output payer validity ->
            Right $
                withCommon payer validity $ do
                    _ <-
                        Tx.payTo'
                            (output ^. addrTxOutL)
                            (MaryValue (Coin 0) (tipAssets output))
                            (BuiltinData (Plutus.B content))
                    pure ()
        )
        "edits the tip output"

handOverTx
    :: Session NoWitness IO
    -> Policy
    -> Integer
    -> TxIn
    -> Addr
    -> IO (Either Refusal Built)
handOverTx session policy seconds reference newHolder =
    spendTip
        session
        policy
        seconds
        reference
        ( \output payer validity -> case inlineDatum output of
            Nothing -> Left (Refused "the tip output carries no inline datum")
            Just datum ->
                Right $
                    withCommon payer validity $ do
                        _ <-
                            Tx.payTo'
                                newHolder
                                (MaryValue (Coin 0) (tipAssets output))
                                (BuiltinData datum)
                        pure ()
        )
        "hands the tip output over"

burnTx
    :: Session NoWitness IO
    -> Policy
    -> Integer
    -> TxIn
    -> IO (Either Refusal Built)
burnTx session policy seconds reference =
    spendTip
        session
        policy
        seconds
        reference
        ( \output payer validity ->
            case tipNames output of
                [name] ->
                    Right $
                        withCommon payer validity $ do
                            Tx.mint
                                (policyId policy)
                                (Map.singleton name (-1))
                                unitRedeemer
                            Tx.attachScript (policyScript policy)
                _ ->
                    Left
                        ( Refused
                            "the tip output holds no single unit under the policy of this fee"
                        )
        )
        "burns the tip unit"
  where
    tipNames output =
        let MultiAsset assets = tipAssets output
        in  [ name
            | (policy', names) <- Map.toList assets
            , policy' == policyId policy
            , (name, _) <- Map.toList names
            , holdsUnits policy' name output == 1
            ]
