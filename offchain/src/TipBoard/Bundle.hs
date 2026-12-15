module TipBoard.Bundle
    ( BundleRefusalText
    , enterpriseOf
    , bundleOf
    , writeBundle
    ) where

import Cardano.Ledger.Address (Addr (..))
import Cardano.Ledger.BaseTypes (Network)
import Cardano.Ledger.Credential
    ( Credential (..)
    , StakeReference (..)
    )
import Cardano.Tx.Ledger (ConwayTx)
import Cardano.Wallet.Tools.Ledger.Bundle
    ( Bundle (..)
    , BundleTransaction (..)
    , bodyDeadline
    , bodyIdentity
    , checkBundle
    , encodeBundle
    , renderBundleRefusal
    )
import Cardano.Wallet.Tools.Ledger.Envelope (transactionEnvelope)
import Data.ByteString qualified as BS
import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Word (Word32)
import Singular.Registry.Wallet (bech32Address)

type BundleRefusalText = String

enterpriseOf :: Addr -> Maybe Addr
enterpriseOf = \case
    Addr network (KeyHashObj key) _ ->
        Just (Addr (network :: Network) (KeyHashObj key) StakeRefNull)
    _ -> Nothing

bundleOf
    :: Word32
    -> Text
    -> Addr
    -> [Text]
    -> ConwayTx
    -> Bundle
bundleOf magic command signer effects tx =
    Bundle
        { bundleCommand = command
        , bundleNetworkMagic = magic
        , bundleStateToken = Nothing
        , bundleSigners = Text.pack (bech32Address signer) :| []
        , bundleTransactions =
            BundleTransaction
                { bundleTxIdentity = bodyIdentity tx
                , bundleTxEnvelope = transactionEnvelope tx
                , bundleTxDeadline = bodyDeadline tx
                , bundleTxEffects = effects
                }
                :| []
        }

writeBundle :: FilePath -> Bundle -> IO (Either BundleRefusalText ())
writeBundle path bundle =
    case checkBundle bundle of
        Left refusal -> pure (Left (renderBundleRefusal refusal))
        Right () -> Right <$> BS.writeFile path (encodeBundle bundle)
