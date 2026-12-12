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
import Control.Tracer (nullTracer)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Lens.Micro ((^.))
import Options.Applicative
    ( Parser
    , auto
    , command
    , defaultPrefs
    , execParser
    , execParserPure
    , handleParseResult
    , help
    , helper
    , hsubparser
    , info
    , long
    , metavar
    , option
    , progDesc
    , strOption
    , (<**>)
    )
import PlutusCore.Data qualified as Plutus
import PlutusTx.Builtins.Internal (BuiltinData (..))
import Singular.Registry.Capabilities (Capabilities (..))
import Singular.Registry.Evidence (Evidenced (..), NoWitness)
import Singular.Registry.LedgerProvider
    ( OutputQuery (..)
    , Session (..)
    )
import Singular.Registry.ProviderSettings (ProviderSettings (..))
import Singular.Registry.SessionIO (parameters, withLatest)
import Singular.Registry.Terminal (withReads)
import Singular.State.Assemble
    ( NoQuery
    , Payer (..)
    , Program
    , findPayer
    , windowFromTip
    )
import System.Environment (getArgs)
import System.Exit (die)
import TipBoard.AssetName (tipAssetName)
import TipBoard.Bundle (bundleOf, enterpriseOf, writeBundle)
import TipBoard.Counting (holdsUnits)
import TipBoard.Options
    ( Provider
    , parseAddress
    , parseTxIn
    , providerParser
    , settingsOf
    )
import TipBoard.Policy (Policy (..), renderPolicyRefusal, tipPolicy)

data Fixture = Fixture
    { fixtureProvider :: Provider
    , fixtureFee :: Integer
    , fixtureAbout :: Text
    , fixtureWallet :: Text
    , fixtureBundle :: FilePath
    , fixtureKind :: Kind
    }

data Kind
    = Bundled Text FilePath
    | Underpaid Text FilePath

fixtureParser :: Parser Fixture
fixtureParser =
    hsubparser $
        command
            "bundled"
            ( info
                ( common
                    <*> ( Bundled
                            <$> strOption
                                ( long "holder"
                                    <> metavar "ADDRESS"
                                    <> help "who holds the bundled output"
                                )
                            <*> strOption
                                ( long "content"
                                    <> metavar "FILE"
                                    <> help "the datum of the bundled output"
                                )
                        )
                )
                ( progDesc
                    "one output holding two tip units with a datum, one holding a unit with none"
                )
            )
            <> command
                "underpaid"
                ( info
                    ( common
                        <*> ( Underpaid
                                <$> strOption
                                    (long "holder" <> metavar "ADDRESS" <> help "who holds the tip")
                                <*> strOption
                                    (long "content" <> metavar "FILE" <> help "the datum of the tip")
                            )
                    )
                    ( progDesc
                        "a one-tip post donating one lovelace less than the fee, built with fixed execution units"
                    )
                )
  where
    common =
        Fixture
            <$> providerParser
            <*> option auto (long "fee" <> metavar "N" <> help "the fee")
            <*> strOption (long "about" <> metavar "ID" <> help "the identifier")
            <*> strOption
                ( long "wallet-address"
                    <> metavar "A"
                    <> help "the funding and signing wallet"
                )
            <*> strOption
                (long "bundle" <> metavar "OUT" <> help "where the bundle is written")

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
main = do
    arguments <- getArgs
    case arguments of
        "shape" : rest -> describeOutput rest
        _ -> buildFixture

describeOutput :: [String] -> IO ()
describeOutput arguments = do
    (provider, fee, about, tip) <-
        handleParseResult
            ( execParserPure
                defaultPrefs
                ( info
                    ( ( (,,,)
                            <$> providerParser
                            <*> option auto (long "fee" <> metavar "N" <> help "the fee")
                            <*> strOption (long "about" <> metavar "ID" <> help "the identifier")
                            <*> strOption
                                (long "tip" <> metavar "TXID#INDEX" <> help "the output to describe")
                      )
                        <**> helper
                    )
                    ( progDesc
                        "what one output holds of the tip asset: its units and its datum"
                    )
                )
                arguments
            )
    policy <- either (die . renderPolicyRefusal) pure (tipPolicy fee)
    reference <- either die pure (parseTxIn tip)
    answer <- withReads nullTracer nullTracer (settingsOf provider) $ \capabilities ->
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

buildFixture :: IO ()
buildFixture = do
    fixture <-
        execParser
            ( info
                (fixtureParser <**> helper)
                (progDesc "the tip board fixtures of the journey")
            )
    policy <-
        either
            (die . renderPolicyRefusal)
            pure
            (tipPolicy (fixtureFee fixture))
    wallet <- either die pure (parseAddress (fixtureWallet fixture))
    let settings = settingsOf (fixtureProvider fixture)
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
                (providerMagic settings)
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
