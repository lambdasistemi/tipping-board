module Main (main) where

import Cardano.Crypto.Hash.Blake2b (Blake2b_256)
import Cardano.Crypto.Hash.Class
    ( hashFromBytes
    , hashToBytes
    , hashWith
    )
import Cardano.Ledger.Address (Addr (..))
import Cardano.Ledger.Api.Scripts.Data
    ( Data (..)
    , Datum (..)
    , dataToBinaryData
    , hashData
    )
import Cardano.Ledger.Api.Tx (mkBasicTx)
import Cardano.Ledger.Api.Tx.Body (mintTxBodyL, mkBasicTxBody)
import Cardano.Ledger.Api.Tx.Out (TxOut, datumTxOutL, mkBasicTxOut)
import Cardano.Ledger.BaseTypes (Network (..), mkTxIxPartial)
import Cardano.Ledger.Coin (Coin (..))
import Cardano.Ledger.Conway (ConwayEra)
import Cardano.Ledger.Credential
    ( Credential (..)
    , StakeReference (..)
    )
import Cardano.Ledger.Hashes (ScriptHash (..), unsafeMakeSafeHash)
import Cardano.Ledger.Keys (KeyHash (..))
import Cardano.Ledger.Mary.Value
    ( AssetName (..)
    , MaryValue (..)
    , MultiAsset (..)
    , PolicyID (..)
    )
import Cardano.Ledger.TxIn (TxId (..), TxIn (..))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Base16 qualified as Base16
import Data.ByteString.Short qualified as Short
import Data.Function ((&))
import Data.List (isInfixOf, nub)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict qualified as Map
import Data.Maybe (fromJust)
import Data.Text qualified as Text
import Data.Word (Word64, Word8)
import Lens.Micro ((.~))
import Options.Applicative (ParserResult (..), renderFailure)
import PlutusCore.Data qualified as Plutus
import Singular.Registry.Bundle
    ( Bundle (..)
    , checkBundle
    , decodeBundle
    , encodeBundle
    )
import Singular.Registry.LedgerProvider
    ( HistoricalTransaction (..)
    , HistoryBlock (..)
    , HistoryRange (..)
    , HistoryStream (..)
    )
import Singular.Registry.Wallet (bech32Address)
import Test.Hspec
import Test.QuickCheck hiding (Failure)
import TipBoard.AssetName (tipAssetName)
import TipBoard.Bundle (bundleOf, enterpriseOf)
import TipBoard.Changes
    ( Change (..)
    , Kind (..)
    , changesWith
    , classifyTransaction
    )
import TipBoard.Counting
    ( Content (..)
    , Tip (..)
    , countTips
    )
import TipBoard.Options
    ( parseCommand
    , parseTxIn
    , renderContent
    , sinceHeight
    )
import TipBoard.Policy (Policy (..), PolicyRefusal (..), tipPolicy)
import TipBoard.Transaction
    ( Refusal (..)
    , postTx
    , requireTip
    , underpaidMessage
    )

policyA :: PolicyID
policyA =
    PolicyID (ScriptHash (fromJust (hashFromBytes (BS.replicate 28 7))))

strangerPolicy :: PolicyID
strangerPolicy =
    PolicyID (ScriptHash (fromJust (hashFromBytes (BS.replicate 28 9))))

nameA :: AssetName
nameA = tipAssetName "about-a"

nameB :: AssetName
nameB = tipAssetName "about-b"

keyHashOf :: Word64 -> KeyHash r
keyHashOf n =
    KeyHash
        ( fromJust
            (hashFromBytes (BS.pack (replicate 27 0 <> [fromIntegral n])))
        )

holderAddr :: Word64 -> Addr
holderAddr n = Addr Testnet (KeyHashObj (keyHashOf n)) StakeRefNull

baseHolderAddr :: Word64 -> Addr
baseHolderAddr n =
    Addr
        Testnet
        (KeyHashObj (keyHashOf n))
        (StakeRefBase (KeyHashObj (keyHashOf (n + 100))))

txIn :: Word64 -> TxIn
txIn n =
    TxIn
        ( TxId
            ( unsafeMakeSafeHash
                ( fromJust
                    (hashFromBytes (BS.replicate 32 (fromIntegral (n `mod` 200))))
                )
            )
        )
        (mkTxIxPartial (toInteger (n `div` 200)))

valueOf :: [(PolicyID, AssetName, Integer)] -> MaryValue
valueOf assets =
    MaryValue
        (Coin 2000000)
        ( MultiAsset
            ( Map.fromListWith
                Map.union
                [ (policy, Map.singleton name quantity)
                | (policy, name, quantity) <- assets
                , quantity > 0
                ]
            )
        )

data DatumShape
    = ShapeNone
    | ShapeHashed
    | ShapeBytes ByteString
    | ShapeNumber Integer
    deriving stock (Show)

data Shape = Shape
    { shapeUnits :: Integer
    , shapeDatum :: DatumShape
    , shapeStrangers :: Bool
    }
    deriving stock (Show)

genShape :: Gen Shape
genShape =
    Shape
        <$> elements [0, 1, 1, 2, 3, 7]
        <*> oneof
            [ pure ShapeNone
            , pure ShapeHashed
            , ShapeBytes . BS.pack <$> listOf (arbitrary :: Gen Word8)
            , ShapeNumber <$> arbitrary
            ]
        <*> arbitrary

outputOf :: Word64 -> Shape -> (TxIn, TxOut ConwayEra)
outputOf n shape =
    ( txIn n
    , mkBasicTxOut
        (holderAddr n)
        ( valueOf
            ( [(policyA, nameA, shapeUnits shape)]
                <> [(strangerPolicy, nameA, 4) | shapeStrangers shape]
                <> [(policyA, nameB, 5) | shapeStrangers shape]
            )
        )
        & datumTxOutL .~ datum
    )
  where
    datum = case shapeDatum shape of
        ShapeNone -> NoDatum
        ShapeHashed -> DatumHash (hashData (Data (Plutus.I 1) :: Data ConwayEra))
        ShapeBytes bytes -> Datum (dataToBinaryData (Data (Plutus.B bytes)))
        ShapeNumber number -> Datum (dataToBinaryData (Data (Plutus.I number)))

counts :: Shape -> Bool
counts shape =
    shapeUnits shape >= 1 && case shapeDatum shape of
        ShapeBytes _ -> True
        ShapeNumber _ -> True
        _ -> False

specificationOf :: [Shape] -> Int
specificationOf = length . filter counts

hexOf :: ByteString -> String
hexOf =
    Text.unpack
        . Text.pack
        . map (toEnum . fromEnum)
        . BS.unpack
        . Base16.encode

policyHex :: PolicyID -> String
policyHex (PolicyID (ScriptHash hash)) = hexOf (hashToBytes hash)

nameBytes :: AssetName -> ByteString
nameBytes (AssetName short) = Short.fromShort short

historical
    :: Word64
    -> [(TxIn, TxOut ConwayEra)]
    -> [(TxIn, TxOut ConwayEra)]
    -> HistoricalTransaction
historical n = historicalMinting n 0 True

historicalMinting
    :: Word64
    -> Integer
    -> Bool
    -> [(TxIn, TxOut ConwayEra)]
    -> [(TxIn, TxOut ConwayEra)]
    -> HistoricalTransaction
historicalMinting n minted valid spent created =
    HistoricalTransaction
        { historicalId = case txIn n of TxIn identity _ -> identity
        , historicalCbor = BS.empty
        , historicalTx =
            mkBasicTx
                ( mkBasicTxBody
                    & mintTxBodyL
                        .~ MultiAsset
                            (Map.singleton policyA (Map.singleton nameA minted))
                )
        , spentOutputs = spent
        , referenceOutputs = []
        , createdOutputs = created
        , scriptValid = valid
        }

bundledTip
    :: Word64 -> Word64 -> Integer -> ByteString -> (TxIn, TxOut ConwayEra)
bundledTip position holder units content =
    ( txIn position
    , mkBasicTxOut (holderAddr holder) (valueOf [(policyA, nameA, units)])
        & datumTxOutL .~ Datum (dataToBinaryData (Data (Plutus.B content)))
    )

datumlessTip :: Word64 -> Word64 -> (TxIn, TxOut ConwayEra)
datumlessTip position holder =
    ( txIn position
    , mkBasicTxOut (holderAddr holder) (valueOf [(policyA, nameA, 1)])
    )

adaOnly :: Word64 -> (TxIn, TxOut ConwayEra)
adaOnly position =
    (txIn position, mkBasicTxOut (holderAddr 1) (valueOf []))

tipOut :: Word64 -> Word64 -> ByteString -> (TxIn, TxOut ConwayEra)
tipOut position holder content =
    ( txIn position
    , mkBasicTxOut (holderAddr holder) (valueOf [(policyA, nameA, 1)])
        & datumTxOutL .~ Datum (dataToBinaryData (Data (Plutus.B content)))
    )

streamOf :: [HistoryBlock] -> HistoryStream IO
streamOf blocks = HistoryStream $ pure $ case blocks of
    [] -> Right Nothing
    block : rest -> Right (Just (block, streamOf rest))

inclusiveProvider
    :: [HistoryBlock]
    -> a
    -> HistoryRange
    -> IO (Either failure (HistoryStream IO))
inclusiveProvider blocks _ range =
    pure . Right . streamOf $
        [ block
        | block <- blocks
        , maybe True (<= blockHeight block) (fromHeight range)
        , maybe True (blockHeight block <=) (throughHeight range)
        ]

kindsOf :: [Change] -> [Kind]
kindsOf = map changeKind

main :: IO ()
main = hspec $ do
    describe "the asset name of an identifier" $ do
        it
            "is the blake2b-256 of its UTF-8 bytes, as an independent implementation computes it"
            $ forM_' vectors
            $ \(identifier, expected) ->
                hexOf (nameBytes (tipAssetName (Text.pack identifier)))
                    `shouldBe` expected
        it "is 32 bytes" $
            property $ \identifier ->
                BS.length (nameBytes (tipAssetName (Text.pack identifier))) === 32
        it "differs between different identifiers" $
            property $ \a b ->
                a /= b ==> tipAssetName (Text.pack a) =/= tipAssetName (Text.pack b)

    describe "what counts as one tip" $ do
        it
            "is one per output with inline data holding at least one unit, whatever the units"
            $ forAll (listOf genShape)
            $ \shapes ->
                let outputs = zipWith outputOf [0 ..] shapes
                in  length (countTips policyA nameA outputs) === specificationOf shapes
        it "reports each counted output once, with its holder and datum" $
            forAll (listOf genShape) $ \shapes ->
                let outputs = zipWith outputOf [0 ..] shapes
                    tips = countTips policyA nameA outputs
                in  conjoin
                        [ tipOutput tip === fst output .&&. tipHolder tip === holderAddr n
                        | (n, output) <- zip [0 ..] outputs
                        , tip <- take 1 [t | t <- tips, tipOutput t == fst output]
                        ]
        it "counts a bundled output of several units once" $
            length
                (countTips policyA nameA [outputOf 1 (Shape 5 (ShapeBytes "x") False)])
                `shouldBe` 1
        it
            "ignores an output holding the asset with no datum and one with a datum hash"
            $ countTips
                policyA
                nameA
                [ outputOf 1 (Shape 1 ShapeNone False)
                , outputOf 2 (Shape 1 ShapeHashed False)
                ]
                `shouldBe` []
        it "ignores outputs holding other assets only" $
            countTips policyA nameB [outputOf 1 (Shape 1 (ShapeBytes "x") False)]
                `shouldBe` []
        it "reads the bytes of the datum as the content" $
            fmap
                tipContent
                ( countTips
                    policyA
                    nameA
                    [outputOf 1 (Shape 1 (ShapeBytes "hello") False)]
                )
                `shouldBe` [ContentBytes "hello"]

    describe "the policy of a fee" $ do
        it "refuses a negative fee" $
            tipPolicy (-1) `shouldBe` Left (NegativeFee (-1))
        it
            "gives the policy id the compiler's own application of the blueprint computes"
            $ forM_'
                [ (0, "7ac9452bf88efb5d6693f9dbf2235d4f291fcd38b1018e3a3dc86cb7")
                , (1000000, "15420dd0a4c0a1a0bf35c575ed7e9825e0e5e381d28552f890a8ec19")
                , (2500000, "ed83e0ceaaf0f51a58760c433573ba76cbe57f0ea1a230af2fc0e5e2")
                ]
            $ \(fee, expected) ->
                fmap (policyHex . policyId) (tipPolicy fee) `shouldBe` Right expected
        it "accepts fee zero and gives each fee its own policy id" $ do
            let ids = [fmap policyId (tipPolicy fee) | fee <- [0, 1, 1000000, 2500000]]
            all (either (const False) (const True)) ids `shouldBe` True
            length (nub ids) `shouldBe` 4

    describe "a post" $ do
        it
            "is refused with the policy's words when its donation is below the fee times its outputs, before any read"
            $ do
                policy <- either (fail . show) pure (tipPolicy 1000000)
                postTx
                    (error "no read may happen")
                    policy
                    nameA
                    (holderAddr 1)
                    [(holderAddr 2, "a"), (holderAddr 3, "b")]
                    1999999
                    3600
                    >>= (`shouldSatisfy` isRefusalOf underpaidMessage)
        it "is refused when it has no output" $ do
            policy <- either (fail . show) pure (tipPolicy 0)
            postTx
                (error "no read may happen")
                policy
                nameA
                (holderAddr 1)
                []
                0
                3600
                >>= (`shouldSatisfy` isRefusalOf "nothing to post")

    describe "what changes classifies" $ do
        let spent = tipOut 10 1 "before"
            edited = tipOut 11 1 "after"
            handed = tipOut 11 2 "before"
        it "a post is a post" $
            kindsOf
                ( classifyTransaction
                    policyA
                    nameA
                    5
                    (historicalMinting 1 1 True [] [tipOut 11 1 "x"])
                )
                `shouldBe` [Posted]
        it "an edit is an edit" $
            kindsOf
                (classifyTransaction policyA nameA 5 (historical 1 [spent] [edited]))
                `shouldBe` [Edited]
        it "a hand-over is a hand-over" $
            kindsOf
                (classifyTransaction policyA nameA 5 (historical 1 [spent] [handed]))
                `shouldBe` [HandedOver]
        it "a burn is a burn, the last tip's included" $
            kindsOf
                ( classifyTransaction
                    policyA
                    nameA
                    5
                    (historicalMinting 1 (-1) True [spent] [])
                )
                `shouldBe` [Burned]
        it
            "a post of several tips is one reshaped change that lists each tip and the mint"
            $ do
                let changes =
                        classifyTransaction
                            policyA
                            nameA
                            5
                            (historicalMinting 1 2 True [] [tipOut 11 1 "x", tipOut 12 2 "y"])
                kindsOf changes `shouldBe` [Reshaped]
                map (length . changeCreated) changes `shouldBe` [2]
                map changeMint changes `shouldBe` [2]
        it "two tips consolidated into one output are no burn" $
            kindsOf
                ( classifyTransaction
                    policyA
                    nameA
                    5
                    ( historical
                        1
                        [tipOut 10 1 "a", tipOut 11 1 "b"]
                        [bundledTip 12 1 2 "a"]
                    )
                )
                `shouldBe` [Reshaped]
        it "a tip whose datum is removed is no burn" $
            kindsOf
                ( classifyTransaction
                    policyA
                    nameA
                    5
                    (historical 1 [spent] [datumlessTip 11 1])
                )
                `shouldBe` [Reshaped]
        it "a datum added to a unit that had none is no post" $
            kindsOf
                ( classifyTransaction
                    policyA
                    nameA
                    5
                    (historical 1 [datumlessTip 10 1] [tipOut 11 1 "x"])
                )
                `shouldBe` [Reshaped]
        it
            "a burn of one unit among two spent tips is one reshaped change, never a burn and an edit"
            $ do
                let changes =
                        classifyTransaction
                            policyA
                            nameA
                            5
                            ( historicalMinting
                                1
                                (-1)
                                True
                                [tipOut 10 1 "a", tipOut 11 1 "b"]
                                [tipOut 12 1 "b"]
                            )
                kindsOf changes `shouldBe` [Reshaped]
                map (length . changeSpent) changes `shouldBe` [2]
                map (length . changeCreated) changes `shouldBe` [1]
                map changeMint changes `shouldBe` [-1]
        it
            "the same two tips recreated in the other order are one reshaped change, no edits"
            $ kindsOf
                ( classifyTransaction
                    policyA
                    nameA
                    5
                    ( historical
                        1
                        [tipOut 10 1 "a", tipOut 11 1 "b"]
                        [tipOut 12 1 "b", tipOut 13 1 "a"]
                    )
                )
                `shouldBe` [Reshaped]
        it "an invalid body changes nothing" $
            classifyTransaction
                policyA
                nameA
                5
                (historicalMinting 1 1 False [] [tipOut 11 1 "x"])
                `shouldBe` []
        it "an unchanged tip is no change" $
            kindsOf
                ( classifyTransaction
                    policyA
                    nameA
                    5
                    (historical 1 [spent] [tipOut 11 1 "before"])
                )
                `shouldBe` []

    describe "an input an edit, hand-over or burn accepts" $ do
        let outputUnder policy' datum =
                mkBasicTxOut (holderAddr 1) (valueOf [(policy', nameA, 1)])
                    & datumTxOutL .~ datum
            inline = Datum (dataToBinaryData (Data (Plutus.B "x")))
        it
            "accepts an output holding a unit of the policy with an inline datum"
            $ do
                policy <- either (fail . show) pure (tipPolicy 1000000)
                requireTip policy (outputUnder (policyId policy) inline)
                    `shouldBe` Right ()
        it "refuses an output holding a unit of another fee's policy" $ do
            policy <- either (fail . show) pure (tipPolicy 1000000)
            other <- either (fail . show) pure (tipPolicy 2500000)
            requireTip policy (outputUnder (policyId other) inline)
                `shouldBe` Left
                    ( Refused
                        "the output is not a tip of this fee: it holds no unit of the policy for this fee"
                    )
        it
            "refuses an output holding only an asset of an unrelated policy, with an inline datum"
            $ do
                policy <- either (fail . show) pure (tipPolicy 1000000)
                requireTip policy (outputUnder strangerPolicy inline)
                    `shouldBe` Left
                        ( Refused
                            "the output is not a tip of this fee: it holds no unit of the policy for this fee"
                        )
        it "refuses an output holding the asset with no datum" $ do
            policy <- either (fail . show) pure (tipPolicy 1000000)
            requireTip policy (outputUnder (policyId policy) NoDatum)
                `shouldBe` Left (Refused "the output is not a tip: it carries no inline datum")
        it "refuses an output holding only ada" $ do
            policy <- either (fail . show) pure (tipPolicy 1000000)
            requireTip policy (snd (adaOnly 1))
                `shouldBe` Left
                    ( Refused
                        "the output is not a tip of this fee: it holds no unit of the policy for this fee"
                    )

    describe "the height asked for" $ do
        it "is refused when no block can follow it" $ do
            sinceHeight "18446744073709551615" `shouldBe` Nothing
            sinceHeight "18446744073709551614"
                `shouldBe` Just 18446744073709551614
        it "is refused by the query itself" $
            changesWith (inclusiveProvider []) policyA nameA maxBound
                `shouldThrow` anyIOException

    describe "a row of the read" $ do
        it "holds one tip whatever the bytes of its content" $
            property $ \bytes ->
                let row = renderContent (ContentBytes (BS.pack bytes))
                in  Text.all (`notElem` ['\n', '\r', '\t']) row
        it "escapes line breaks and tabs in text" $
            renderContent (ContentBytes "one\ntwo\tthree\\")
                `shouldBe` "text:one\\ntwo\\tthree\\\\"
        it "marks bytes that are no text as hex" $
            renderContent (ContentBytes (BS.pack [255, 254]))
                `shouldBe` "hex:fffe"

    describe "the compiled policy"
        $ it
            "is the code the compiler's own application of the blueprint carries"
        $ forM_'
            [
                ( 0
                , "87ba32a908c9f74b00d63be1c90125ab79181990fd51a66dd2491cd59cbbb2f1"
                )
            ,
                ( 1000000
                , "d9239dadb5e6a2d4bf3fae5d01f4391c179fc84626b4e9fc3983f7016f470127"
                )
            ,
                ( 2500000
                , "b6acf863d5cb0a2a393244168253c3b5e28beb84dbe17653dcaef78c698ccd3b"
                )
            ]
        $ \(fee, expected) ->
            fmap
                ( hexOf
                    . hashToBytes
                    . hashWith @Blake2b_256 id
                    . Short.fromShort
                    . policyCode
                )
                (tipPolicy fee)
                `shouldBe` Right expected

    describe "the changes after a height" $ do
        let block height kinds' =
                HistoryBlock
                    height
                    (historical height [] [tipOut (height + 50) 1 "x" | _ <- kinds'] :| [])
            blocks = [block 3 [()], block 4 [()], block 5 [()]]
        it
            "lists only blocks strictly after the height, though the provider's bounds are inclusive"
            $ do
                found <- changesWith (inclusiveProvider blocks) policyA nameA 3
                map changeHeight found `shouldBe` [4, 5]
        it "lists nothing after the last block" $ do
            found <- changesWith (inclusiveProvider blocks) policyA nameA 5
            found `shouldBe` []

    describe "a bundle" $ do
        let tx = mkBasicTx mkBasicTxBody
        it "round trips and passes the offline check" $ do
            let bundle = bundleOf 42 "tip-board post" (holderAddr 1) ["a claim"] tx
            decodeBundle (encodeBundle bundle) `shouldBe` Right bundle
            checkBundle bundle `shouldBe` Right ()
        it
            "names the enterprise address of the payment key whatever the holder's staking part"
            $ do
                signer <-
                    maybe (fail "no signer") pure (enterpriseOf (baseHolderAddr 4))
                let bundle = bundleOf 42 "tip-board edit" signer [] tx
                signer `shouldBe` holderAddr 4
                bundleSigners bundle
                    `shouldBe` Text.pack (bech32Address (holderAddr 4)) :| []
        it "has no signer for a script-held address" $
            enterpriseOf
                ( Addr
                    Testnet
                    ( ScriptHashObj
                        (ScriptHash (fromJust (hashFromBytes (BS.replicate 28 1))))
                    )
                    StakeRefNull
                )
                `shouldBe` Nothing

    describe "the output reference" $ do
        it "reads TXID#INDEX and refuses anything else" $ do
            parseTxIn (Text.pack (replicate 64 'a' <> "#3"))
                `shouldSatisfy` either (const False) (const True)
            parseTxIn "nonsense" `shouldSatisfy` either (const True) (const False)
            parseTxIn (Text.pack (replicate 63 'a' <> "#3"))
                `shouldSatisfy` either (const True) (const False)

    describe "the command line" $ do
        it "takes no key, key file or passphrase on any command" $ do
            let helps = [helpOf [command', "--help"] | command' <- commands]
            length helps `shouldBe` length commands
            forM_' helps $ \help -> do
                help `shouldSatisfy` (not . null)
                help `shouldSatisfy` (not . mentionsKey)
        it "refuses a post with no output" $
            parseCommand
                [ "post"
                , "--koios-url"
                , "u"
                , "--network-magic"
                , "1"
                , "--fee"
                , "1"
                , "--about"
                , "x"
                , "--donation"
                , "1"
                , "--wallet-address"
                , "a"
                , "--bundle"
                , "b"
                ]
                `shouldSatisfy` isFailure
  where
    forM_' items body = mapM_ body items
    isRefusalOf expected = \case
        Left (Refused why) -> why == expected
        Right _ -> False
    isFailure = \case
        Failure _ -> True
        _ -> False
    commands =
        [ "policy"
        , "post"
        , "edit"
        , "hand-over"
        , "burn"
        , "read"
        , "changes"
        , "submit"
        ]
    helpOf arguments = case parseCommand arguments of
        Failure failure -> fst (renderFailure failure "tip-board")
        _ -> ""
    mentionsKey text =
        any
            (`isInfixOf` text)
            ["skey", "passphrase", "signing-key", "--key", "--vault", "mnemonic"]
    vectors =
        [
            ( "EINmHd5g7iV-UldkkkKyBIH052bIyxZNBn9pq-zNrYoS"
            , "e008fb75cf134441d331d0d214149236ad5ab823d5c78a74b20dabf88494b5bc"
            )
        ,
            ( ""
            , "0e5751c026e543b2e8ab2eb06099daa1d1e5df47778f7787faab45cdf12fe3a8"
            )
        ,
            ( "a"
            , "8928aae63c84d87ea098564d1e03ad813f107add474e56aedd286349c0c03ea4"
            )
        ,
            ( "tipping-board/identifier"
            , "14795e4aa37bb6f35379a433e2c9e3ed7a6b767668f7eb9d439ee4b866b3a724"
            )
        ]
