{-# LANGUAGE TemplateHaskell #-}

module TipBoard.Policy
    ( Policy (..)
    , PolicyRefusal (..)
    , renderPolicyRefusal
    , tipPolicy
    , mintValidatorTitle
    ) where

import Cardano.Ledger.Conway (ConwayEra)
import Cardano.Ledger.Core (Script, hashScript)
import Cardano.Ledger.Mary.Value (PolicyID (..))
import Data.Aeson qualified as Aeson
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString.Short (ShortByteString)
import Data.FileEmbed (embedFile)
import Data.Text (Text)
import Data.Text qualified as Text
import Singular.Registry.Blueprint
    ( applyIntParam
    , extractCompiledCode
    )
import Singular.Registry.TxBuilder.Internal (scriptFromBytes)

data Policy = Policy
    { policyFee :: Integer
    , policyScript :: Script ConwayEra
    , policyId :: PolicyID
    , policyCode :: ShortByteString
    }
    deriving stock (Eq, Show)

data PolicyRefusal
    = NegativeFee Integer
    | BlueprintUnreadable String
    | ValidatorMissing Text
    deriving stock (Eq, Show)

renderPolicyRefusal :: PolicyRefusal -> String
renderPolicyRefusal = \case
    NegativeFee fee -> "the fee " <> show fee <> " is negative"
    BlueprintUnreadable why -> "the committed blueprint cannot be read: " <> why
    ValidatorMissing title ->
        "the committed blueprint has no validator " <> Text.unpack title

mintValidatorTitle :: Text
mintValidatorTitle = "tip_asset.tip_asset.mint"

blueprintBytes :: ByteString
blueprintBytes = $(embedFile "data/plutus.json")

tipPolicy :: Integer -> Either PolicyRefusal Policy
tipPolicy fee
    | fee < 0 = Left (NegativeFee fee)
    | otherwise = do
        blueprint <-
            first BlueprintUnreadable (Aeson.eitherDecodeStrict' blueprintBytes)
        code <-
            maybe
                (Left (ValidatorMissing mintValidatorTitle))
                Right
                (extractCompiledCode mintValidatorTitle blueprint)
        let applied = applyIntParam fee code
            script = scriptFromBytes "tip-board" applied
        pure
            Policy
                { policyFee = fee
                , policyScript = script
                , policyId = PolicyID (hashScript script)
                , policyCode = applied
                }
