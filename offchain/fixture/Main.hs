module Main (main) where

import Cardano.Ledger.Address (Addr)
import Cardano.Ledger.Alonzo.Scripts (AsIx)
import Cardano.Ledger.Alonzo.TxWits (Redeemers (..))
import Cardano.Ledger.Api.Scripts.Data (Datum (..))
import Cardano.Ledger.Api.Tx (witsTxL)
import Cardano.Ledger.Api.Tx.Out (datumTxOutL)
import Cardano.Ledger.Api.Tx.Wits (rdmrsTxWitsL)
import Cardano.Ledger.Coin (Coin (..))
import Cardano.Ledger.Conway (ConwayEra)
import Cardano.Ledger.Conway.Scripts (ConwayPlutusPurpose)
import Cardano.Ledger.Mary.Value
    ( AssetName
    , MaryValue (..)
    , MultiAsset (..)
    , PolicyID
    )
import Cardano.Ledger.Plutus.ExUnits (ExUnits (..))
import Cardano.Tx.Build qualified as Tx
import Cardano.Tx.Ledger (ConwayTx)
import Cardano.Wallet.Tools.Wallet
    ( ProviderSettings (..)
    , withWalletSettings
    )
import Cardano.Wallet.Tools.Wallet.Settings (providerSettingsParser)
import Control.Tracer (nullTracer)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Lens.Micro ((^.))
import OptEnvConf
    ( Parser
    , auto
    , command
    , commands
    , help
    , long
    , metavar
    , option
    , reader
    , runParser
    , setting
    , str
    )
import PlutusCore.Data qualified as Plutus
import PlutusTx.Builtins.Internal (BuiltinData (..))
import Singular.Registry.Capabilities (Capabilities (..))
import Singular.Registry.Evidence (Evidenced (..), NoWitness)
import Singular.Registry.LedgerProvider
    ( OutputQuery (..)
    , Session (..)
    )
import Singular.Registry.ProviderSettings qualified as Singular
import Singular.Registry.SessionIO (parameters, withLatest)
import Singular.Registry.Terminal (withReads)
import Singular.State.Assemble
    ( NoQuery
    , Payer (..)
    , Program
    , findPayer
    , windowFromTip
    )
import System.Exit (die)
import TipBoard.AssetName (tipAssetName)
import TipBoard.Bundle (bundleOf, enterpriseOf, writeBundle)
import TipBoard.Counting (holdsUnits)
import TipBoard.Identity (boardVersion)
import TipBoard.Options (boardMount, parseAddress, parseTxIn)
import TipBoard.Policy (Policy (..), renderPolicyRefusal, tipPolicy)

data Fixture = Fixture
    { fixtureProvider :: ProviderSettings
    , fixtureFee :: Integer
    , fixtureAbout :: Text
    , fixtureWallet :: Text
    , fixtureBundle :: FilePath
    , fixtureKind :: Kind
    }

data Kind
    = Bundled Text FilePath
    | Underpaid Text FilePath

-- | What the fixture program was asked to do.
data Action
    = Build Fixture
    | Describe ProviderSettings Integer Text Text

actionParser :: Parser Action
actionParser =
    commands
        [ command
            "bundled"
            "one output holding two tip units with a datum, one holding a unit with none"
            ( shared . fmap Build $
                common
                    <*> ( Bundled
                            <$> textOption "holder" "ADDRESS" "who holds the bundled output"
                            <*> fileOption "content" "FILE" "the datum of the bundled output"
                        )
            )
        , command
            "underpaid"
            "a one-tip post donating one lovelace less than the fee, built with fixed execution units"
            ( shared . fmap Build $
                common
                    <*> ( Underpaid
                            <$> textOption "holder" "ADDRESS" "who holds the tip"
                            <*> fileOption "content" "FILE" "the datum of the tip"
                        )
            )
        , command
            "shape"
            "what one output holds of the tip asset: its units and its datum"
            ( shared $
                Describe
                    <$> providerSettingsParser
                    <*> feeOption
                    <*> textOption "about" "ID" "the identifier"
                    <*> textOption "tip" "TXID#INDEX" "the output to describe"
            )
        ]
  where
    shared = withWalletSettings boardMount
    feeOption =
        setting
            [option, long "fee", reader auto, metavar "N", help "the fee"]
    common =
        Fixture
            <$> providerSettingsParser
            <*> feeOption
            <*> textOption "about" "ID" "the identifier"
            <*> textOption "wallet-address" "A" "the funding and signing wallet"
            <*> fileOption "bundle" "OUT" "where the bundle is written"

textOption :: String -> String -> String -> Parser Text
textOption flag variable description =
    Text.pack <$> fileOption flag variable description

fileOption :: String -> String -> String -> Parser String
fileOption flag variable description =
    setting
        [ option
        , long flag
        , reader str
        , metavar variable
        , help description
        ]

unitRedeemer :: BuiltinData
unitRedeemer = BuiltinData (Plutus.Constr 0 [])

units :: PolicyID -> AssetName -> Integer -> MaryValue
units policy name count =
    MaryValue
        (Coin 0)
        (MultiAsset (Map.singleton policy (Map.singleton name count)))

fixedUnits :: ExUnits
fixedUnits = ExUnits 500000 200000000

fixedEvaluation
    :: ConwayTx
    -> IO
        (Map.Map (ConwayPlutusPurpose AsIx ConwayEra) (Either String ExUnits))
fixedEvaluation tx =
    let Redeemers redeemers = tx ^. witsTxL . rdmrsTxWitsL
    in  pure (Map.map (const (Right fixedUnits)) redeemers)

main :: IO ()
main =
    runParser
        boardVersion
        "the tip board fixtures of the journey"
        actionParser
        >>= \case
            Build fixture -> buildFixture fixture
            Describe provider fee about tip -> describeOutput provider fee about tip

describeOutput :: ProviderSettings -> Integer -> Text -> Text -> IO ()
describeOutput provider fee about tip = do
    policy <- either (die . renderPolicyRefusal) pure (tipPolicy fee)
    reference <- either die pure (parseTxIn tip)
    answer <- withReads nullTracer nullTracer (registrySettings provider) $ \capabilities ->
        withLatest (capReads capabilities) $ \session -> outputs session (AtTxIn reference)
    case answer of
        Right evidenced | [(_, output)] <- value evidenced -> do
            putStrLn
                ( "units "
                    <> show (holdsUnits (policyId policy) (tipAssetName about) output)
                )
            putStrLn $ case output ^. datumTxOutL of
                NoDatum -> "datum none"
                DatumHash _ -> "datum hash"
                Datum _ -> "datum inline"
        _ -> die "the output is not live"

-- | The settings the registry library opens its reads from.
registrySettings :: ProviderSettings -> Singular.ProviderSettings
registrySettings provider =
    Singular.ProviderSettings
        { Singular.providerUrl = koiosUrl provider
        , Singular.providerMagic = fromIntegral (koiosMagic provider)
        , Singular.providerTokenFile = koiosTokenFile provider
        , Singular.providerTimeDirectory = koiosNetworkTime provider
        }

buildFixture :: Fixture -> IO ()
buildFixture fixture = do
    policy <-
        either
            (die . renderPolicyRefusal)
            pure
            (tipPolicy (fixtureFee fixture))
    wallet <- either die pure (parseAddress (fixtureWallet fixture))
    let settings = registrySettings (fixtureProvider fixture)
    built <- withReads nullTracer nullTracer settings $ \capabilities ->
        withLatest (capReads capabilities) $ \session ->
            case fixtureKind fixture of
                Bundled holderText file -> do
                    holder <- either die pure (parseAddress holderText)
                    content <- BS.readFile file
                    construct
                        session
                        (3 * policyFee policy)
                        wallet
                        ( bundledProgram
                            policy
                            (tipAssetName (fixtureAbout fixture))
                            wallet
                            holder
                            content
                        )
                Underpaid holderText file -> do
                    holder <- either die pure (parseAddress holderText)
                    content <- BS.readFile file
                    construct
                        session
                        (policyFee policy - 1)
                        wallet
                        ( underpaidProgram
                            policy
                            (tipAssetName (fixtureAbout fixture))
                            holder
                            content
                        )
    signer <-
        maybe
            (die "the wallet address is not held by a payment key")
            pure
            (enterpriseOf wallet)
    let bundle =
            bundleOf
                (koiosMagic (fixtureProvider fixture))
                "tip-board-fixture"
                signer
                ["a fixture built outside the tool"]
                built
    written <- writeBundle (fixtureBundle fixture) bundle
    either die pure written
    putStrLn (fixtureBundle fixture)

bundledProgram
    :: Policy
    -> AssetName
    -> Addr
    -> Addr
    -> ByteString
    -> Integer
    -> Program ()
bundledProgram policy name wallet holder content donation = do
    _ <-
        Tx.payTo'
            holder
            (units (policyId policy) name 2)
            (BuiltinData (Plutus.B content))
    _ <- Tx.payTo wallet (units (policyId policy) name 1)
    Tx.mint (policyId policy) (Map.singleton name 3) unitRedeemer
    Tx.attachScript (policyScript policy)
    Tx.donateToTreasury (Coin donation)

underpaidProgram
    :: Policy
    -> AssetName
    -> Addr
    -> ByteString
    -> Integer
    -> Program ()
underpaidProgram policy name holder content donation = do
    _ <-
        Tx.payTo'
            holder
            (units (policyId policy) name 1)
            (BuiltinData (Plutus.B content))
    Tx.mint (policyId policy) (Map.singleton name 1) unitRedeemer
    Tx.attachScript (policyScript policy)
    Tx.donateToTreasury (Coin donation)

construct
    :: Session NoWitness IO
    -> Integer
    -> Addr
    -> (Integer -> Program ())
    -> IO ConwayTx
construct session donation wallet program = do
    found <- findPayer session wallet
    payer <-
        either
            ( const
                (die "the wallet has no ada-only output or is not a payment key")
            )
            pure
            found
    window <- windowFromTip session 3600000
    upper <- maybe (die "no usable validity interval") (pure . snd) window
    protocol <- parameters session
    built <-
        Tx.build
            (Tx.mkPParamsBound protocol)
            (Tx.InterpretIO noQuery)
            fixedEvaluation
            [payerFunding payer]
            []
            wallet
            ( do
                program donation
                Tx.validTo upper
                Tx.collateral (fst (payerFunding payer))
                Tx.requireSignature (payerKey payer)
            )
    either (die . show) pure built
  where
    noQuery :: NoQuery a -> IO b
    noQuery query = case query of {}
