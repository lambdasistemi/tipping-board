module TipBoard.Command (run) where

import Cardano.Crypto.Hash.Class (hashToBytes)
import Cardano.Ledger.Hashes (ScriptHash (..))
import Cardano.Ledger.Mary.Value (PolicyID (..))
import Cardano.Wallet.Tools.Wallet
    ( ProviderSettings (..)
    , runWallet
    , walletChainBackend
    )
import Control.Exception (SomeException, try)
import Control.Monad (forM_)
import Control.Tracer (nullTracer)
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Short qualified as Short
import Data.Text (Text)
import Data.Text.IO qualified as Text.IO
import Singular.Registry.Evidence (NoWitness)
import Singular.Registry.LedgerProvider (Network (..), Session)
import Singular.Registry.ProviderSettings qualified as Singular
import Singular.Registry.SessionIO (withLatest)
import Singular.Registry.Terminal (Capabilities (..), withReads)
import System.Exit (ExitCode (..), exitWith)
import System.IO (hPutStrLn, stderr)
import TipBoard.AssetName (tipAssetName)
import TipBoard.Bundle (bundleOf, writeBundle)
import TipBoard.Changes (changesAfter)
import TipBoard.Options
    ( Command (..)
    , boardMount
    , hex
    , parseAddress
    , parseTxIn
    , renderChange
    , renderTip
    )
import TipBoard.Policy
    ( Policy (..)
    , renderPolicyRefusal
    , tipPolicy
    )
import TipBoard.Read (readTips)
import TipBoard.Transaction
    ( Built (..)
    , burnTx
    , editTx
    , handOverTx
    , postTx
    , renderRefusal
    )

failWith :: String -> IO a
failWith message = do
    hPutStrLn stderr ("tip-board: " <> message)
    exitWith (ExitFailure 1)

orFail :: Either String a -> IO a
orFail = either failWith pure

-- | The settings the registry library opens its reads from.
registrySettings :: ProviderSettings -> Singular.ProviderSettings
registrySettings provider =
    Singular.ProviderSettings
        { Singular.providerUrl = koiosUrl provider
        , Singular.providerMagic = fromIntegral (koiosMagic provider)
        , Singular.providerTokenFile = koiosTokenFile provider
        , Singular.providerTimeDirectory = koiosNetworkTime provider
        }

withSession
    :: ProviderSettings -> (Network -> Session NoWitness IO -> IO a) -> IO a
withSession provider body =
    withReads nullTracer nullTracer (registrySettings provider) $ \capabilities ->
        let (network, _) = capReads capabilities
        in  withLatest (capReads capabilities) (body network)

policyFor :: Integer -> IO Policy
policyFor fee = orFail (first renderPolicyRefusal (tipPolicy fee))

readContent :: FilePath -> IO ByteString
readContent path = do
    attempt <- try (BS.readFile path)
    case attempt of
        Right bytes -> pure bytes
        Left failure ->
            failWith
                ("cannot read " <> path <> ": " <> show (failure :: SomeException))

finishWrite
    :: ProviderSettings
    -> Text
    -> FilePath
    -> Either String Built
    -> IO ()
finishWrite provider commandName bundlePath built = do
    Built{builtTransaction, builtSigner, builtEffects} <- orFail built
    let bundle =
            bundleOf
                (koiosMagic provider)
                ("tip-board " <> commandName)
                builtSigner
                builtEffects
                builtTransaction
    written <- writeBundle bundlePath bundle
    orFail written
    putStrLn bundlePath

run :: Command -> IO ()
run = \case
    ShowPolicy fee -> do
        policy <- policyFor fee
        let PolicyID (ScriptHash hash) = policyId policy
        Text.IO.putStrLn ("policy-id " <> hex (hashToBytes hash))
        Text.IO.putStrLn
            ("script " <> hex (Short.fromShort (policyCode policy)))
    Post
        provider
        fee
        about
        outputs
        donation
        walletAddress
        bundlePath
        seconds -> do
            policy <- policyFor fee
            poster <- orFail (parseAddress walletAddress)
            placed <- forM' outputs $ \(address, file) -> do
                holder <- orFail (parseAddress address)
                content <- readContent file
                pure (holder, content)
            built <- withSession provider $ \_ session ->
                postTx
                    session
                    policy
                    (tipAssetName about)
                    poster
                    placed
                    donation
                    seconds
            finishWrite provider "post" bundlePath (first renderRefusal built)
    Edit provider fee tip contentFile bundlePath seconds -> do
        policy <- policyFor fee
        reference <- orFail (parseTxIn tip)
        content <- readContent contentFile
        built <- withSession provider $ \_ session ->
            editTx session policy seconds reference content
        finishWrite provider "edit" bundlePath (first renderRefusal built)
    HandOver provider fee tip to bundlePath seconds -> do
        policy <- policyFor fee
        reference <- orFail (parseTxIn tip)
        newHolder <- orFail (parseAddress to)
        built <- withSession provider $ \_ session ->
            handOverTx session policy seconds reference newHolder
        finishWrite
            provider
            "hand-over"
            bundlePath
            (first renderRefusal built)
    Burn provider fee tip bundlePath seconds -> do
        policy <- policyFor fee
        reference <- orFail (parseTxIn tip)
        built <- withSession provider $ \_ session ->
            burnTx session policy seconds reference
        finishWrite provider "burn" bundlePath (first renderRefusal built)
    Read provider fee about -> do
        policy <- policyFor fee
        tips <- withSession provider $ \_ session ->
            readTips session policy (tipAssetName about)
        forM_ tips (Text.IO.putStrLn . renderTip)
    Changes provider fee about since -> do
        policy <- policyFor fee
        changes <- withSession provider $ \_ session ->
            changesAfter session (policyId policy) (tipAssetName about) since
        forM_ changes (Text.IO.putStrLn . renderChange)
    Wallet walletCommand -> do
        backend <- walletChainBackend walletCommand
        runWallet boardMount backend walletCommand >>= exitWith
  where
    forM' xs f = mapM f xs
