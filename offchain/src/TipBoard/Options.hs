module TipBoard.Options
    ( Command (..)
    , Provider (..)
    , commandParser
    , providerParser
    , settingsOf
    , parseCommand
    , sinceHeight
    , parseTxIn
    , parseAddress
    , renderTip
    , renderTxIn
    , renderContent
    , escapeRow
    , hex
    , renderChange
    ) where

import Cardano.Crypto.Hash.Class (hashFromBytes, hashToBytes)
import Cardano.Ledger.Address (Addr, decodeAddrEither)
import Cardano.Ledger.BaseTypes (mkTxIxPartial, txIxToInt)
import Cardano.Ledger.Hashes (extractHash, unsafeMakeSafeHash)
import Cardano.Ledger.TxIn (TxId (..), TxIn (..))
import Codec.Binary.Bech32 qualified as Bech32
import Data.Aeson qualified as Aeson
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString.Base16 qualified as Base16
import Data.ByteString.Char8 qualified as Char8
import Data.ByteString.Lazy qualified as BSL
import Data.Char (isControl)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8', encodeUtf8)
import Data.Text.Encoding qualified as Text (decodeUtf8With)
import Data.Word (Word64)
import Numeric (showHex)
import Options.Applicative
    ( Parser
    , ParserResult
    , auto
    , command
    , defaultPrefs
    , execParserPure
    , help
    , helper
    , hsubparser
    , info
    , long
    , many
    , maybeReader
    , metavar
    , option
    , optional
    , progDesc
    , showDefault
    , some
    , strArgument
    , strOption
    , value
    , (<**>)
    )
import Singular.Registry.ProviderSettings (ProviderSettings (..))
import Singular.Registry.Wallet (bech32Address)
import Text.Read (readMaybe)
import TipBoard.Changes (Change (..), Kind (..), renderKind)
import TipBoard.Counting (Content (..), Tip (..))

data Provider = Provider
    { providerUrlOption :: String
    , providerMagicOption :: Word
    , providerTokenOption :: Maybe FilePath
    , providerTimeOption :: Maybe FilePath
    }
    deriving stock (Eq, Show)

data Command
    = ShowPolicy Integer
    | Post
        Provider
        Integer
        Text
        [(Text, FilePath)]
        Integer
        Text
        FilePath
        Integer
    | Edit Provider Integer Text FilePath FilePath Integer
    | HandOver Provider Integer Text Text FilePath Integer
    | Burn Provider Integer Text FilePath Integer
    | Read Provider Integer Text
    | Changes Provider Integer Text Word64
    | Submit Provider FilePath [FilePath]
    deriving stock (Eq, Show)

providerParser :: Parser Provider
providerParser =
    Provider
        <$> strOption
            ( long "koios-url"
                <> metavar "URL"
                <> help "the Koios-shaped provider to read from and submit to"
            )
        <*> option
            auto
            ( long "network-magic"
                <> metavar "N"
                <> help "the network magic of the chain"
            )
        <*> optional
            ( strOption
                ( long "koios-token-file"
                    <> metavar "FILE"
                    <> help "a file holding the provider's access token"
                )
            )
        <*> optional
            ( strOption
                ( long "network-time"
                    <> metavar "DIRECTORY"
                    <> help "the pinned network time files"
                )
            )

feeParser :: Parser Integer
feeParser =
    option
        auto
        ( long "fee"
            <> metavar "N"
            <> help "the fee in lovelace of the tip board whose policy applies"
        )

aboutParser :: Parser Text
aboutParser =
    strOption
        ( long "about"
            <> metavar "ID"
            <> help "the identifier the tips are about"
        )

bundleParser :: Parser FilePath
bundleParser =
    strOption
        ( long "bundle"
            <> metavar "OUT"
            <> help "where the unsigned bundle is written, to be signed offline"
        )

tipParser :: Parser Text
tipParser =
    strOption
        ( long "tip"
            <> metavar "TXIN"
            <> help "the tip output, as TXID#INDEX"
        )

validForParser :: Parser Integer
validForParser =
    option
        auto
        ( long "valid-for"
            <> metavar "SECONDS"
            <> value 3600
            <> showDefault
            <> help "how long the bundle's transaction stays valid"
        )

outputParser :: Parser (Text, FilePath)
outputParser =
    option
        (maybeReader splitOutput)
        ( long "output"
            <> metavar "ADDRESS=FILE"
            <> help
                "one tip: the address that holds it and the file holding its content"
        )
  where
    splitOutput spelled =
        case break (== '=') spelled of
            (address, '=' : file)
                | not (null address) && not (null file) ->
                    Just (Text.pack address, file)
            _ -> Nothing

commandParser :: Parser Command
commandParser =
    hsubparser $
        command
            "policy"
            ( info
                (ShowPolicy <$> feeParser)
                (progDesc "print the policy id and script for a fee")
            )
            <> command
                "post"
                ( info
                    ( Post
                        <$> providerParser
                        <*> feeParser
                        <*> aboutParser
                        <*> some outputParser
                        <*> option
                            auto
                            ( long "donation"
                                <> metavar "D"
                                <> help "lovelace donated to the treasury"
                            )
                        <*> strOption
                            ( long "wallet-address"
                                <> metavar "A"
                                <> help "the address that funds the post and whose wallet signs it"
                            )
                        <*> bundleParser
                        <*> validForParser
                    )
                    (progDesc "post tips about an identifier")
                )
            <> command
                "edit"
                ( info
                    ( Edit
                        <$> providerParser
                        <*> feeParser
                        <*> tipParser
                        <*> strOption
                            ( long "content"
                                <> metavar "FILE"
                                <> help "the file holding the new content"
                            )
                        <*> bundleParser
                        <*> validForParser
                    )
                    (progDesc "replace the content of a tip you hold")
                )
            <> command
                "hand-over"
                ( info
                    ( HandOver
                        <$> providerParser
                        <*> feeParser
                        <*> tipParser
                        <*> strOption
                            ( long "to"
                                <> metavar "ADDRESS"
                                <> help "the address that holds the tip afterwards"
                            )
                        <*> bundleParser
                        <*> validForParser
                    )
                    (progDesc "give a tip you hold to another address")
                )
            <> command
                "burn"
                ( info
                    ( Burn
                        <$> providerParser
                        <*> feeParser
                        <*> tipParser
                        <*> bundleParser
                        <*> validForParser
                    )
                    (progDesc "burn a tip you hold")
                )
            <> command
                "read"
                ( info
                    (Read <$> providerParser <*> feeParser <*> aboutParser)
                    ( progDesc
                        "list the tips about an identifier; the answer is not proved"
                    )
                )
            <> command
                "changes"
                ( info
                    ( Changes
                        <$> providerParser
                        <*> feeParser
                        <*> aboutParser
                        <*> option
                            (maybeReader sinceHeight)
                            ( long "since"
                                <> metavar "HEIGHT"
                                <> help "list changes in blocks strictly after this height"
                            )
                    )
                    (progDesc "list what happened to the tips about an identifier")
                )
            <> command
                "submit"
                ( info
                    ( Submit
                        <$> providerParser
                        <*> strArgument (metavar "BUNDLE")
                        <*> many
                            ( strOption
                                ( long "witnesses"
                                    <> metavar "FILE"
                                    <> help "a witness file or a directory of them"
                                )
                            )
                    )
                    (progDesc "submit a bundle with the witnesses its signers made")
                )

sinceHeight :: String -> Maybe Word64
sinceHeight spelled = do
    height <- readMaybe spelled
    if height < maxBound then Just height else Nothing

parseCommand :: [String] -> ParserResult Command
parseCommand =
    execParserPure
        defaultPrefs
        (info (commandParser <**> helper) (progDesc "the tip board"))

settingsOf :: Provider -> ProviderSettings
settingsOf provider =
    ProviderSettings
        { providerUrl = providerUrlOption provider
        , providerMagic = fromIntegral (providerMagicOption provider)
        , providerTokenFile = providerTokenOption provider
        , providerTimeDirectory = providerTimeOption provider
        }

parseAddress :: Text -> Either String Addr
parseAddress given = do
    (_, dataPart) <- first (const notBech32) (Bech32.decode given)
    bytes <-
        maybe (Left notBech32) Right (Bech32.dataPartToBytes dataPart)
    first (const notBech32) (decodeAddrEither bytes)
  where
    notBech32 = Text.unpack given <> " is not a bech32 address"

parseTxIn :: Text -> Either String TxIn
parseTxIn given = case Text.breakOn "#" given of
    (digits, rest)
        | Just indexText <- Text.stripPrefix "#" rest
        , Just index <- readMaybe (Text.unpack indexText) :: Maybe Integer
        , index >= 0 && index < 65536
        , Right bytes <- Base16.decode (encodeUtf8 digits)
        , Just hash <- hashFromBytes bytes ->
            Right
                ( TxIn
                    (TxId (unsafeMakeSafeHash hash))
                    (mkTxIxPartial index)
                )
    _ ->
        Left (Text.unpack given <> " is not a TXID#INDEX output reference")

renderContent :: Content -> Text
renderContent = \case
    ContentBytes bytes -> case decodeUtf8' bytes of
        Right text -> "text:" <> escapeRow text
        Left _ -> "hex:" <> hex bytes
    ContentOther datum -> "datum:" <> escapeRow (Text.pack (show datum))

escapeRow :: Text -> Text
escapeRow = Text.concatMap $ \character -> case character of
    '\\' -> "\\\\"
    '\t' -> "\\t"
    '\n' -> "\\n"
    '\r' -> "\\r"
    _
        | isControl character || character == '\x2028' || character == '\x2029' ->
            "\\u"
                <> Text.justifyRight 4 '0' (Text.pack (showHex (fromEnum character) ""))
        | otherwise -> Text.singleton character

hex :: ByteString -> Text
hex = decodeUtfLenient . Base16.encode
  where
    decodeUtfLenient = Text.pack . Char8.unpack

renderTxId :: TxId -> Text
renderTxId (TxId identity) = hex (hashToBytes (extractHash identity))

renderTxIn :: TxIn -> Text
renderTxIn (TxIn identity index) =
    renderTxId identity <> "#" <> Text.pack (show (txIxToInt index))

renderTip :: Tip -> Text
renderTip tip =
    Text.intercalate
        "\t"
        [ renderTxIn (tipOutput tip)
        , Text.pack (bech32Address (tipHolder tip))
        , renderContent (tipContent tip)
        ]

renderChange :: Change -> Text
renderChange change =
    Text.intercalate
        "\t"
        ( [ Text.pack (show (changeHeight change))
          , renderTxId (changeTransaction change)
          , Text.pack (renderKind (changeKind change))
          ]
            <> case (changeKind change, changeCreated change, changeSpent change) of
                (Reshaped, _, _) ->
                    [ "mint=" <> Text.pack (show (changeMint change))
                    , decodeUtf8Lenient
                        ( BSL.toStrict
                            ( Aeson.encode
                                ( Aeson.object
                                    [ "spent" Aeson..= map tipJson (changeSpent change)
                                    , "created" Aeson..= map tipJson (changeCreated change)
                                    ]
                                )
                            )
                        )
                    ]
                (_, tip : _, _) -> [holderOf tip, renderContent (tipContent tip)]
                (_, [], tip : _) -> [holderOf tip, renderContent (tipContent tip)]
                _ -> ["", ""]
        )
  where
    holderOf = Text.pack . bech32Address . tipHolder
    tipJson tip =
        Aeson.object
            [ "output" Aeson..= renderTxIn (tipOutput tip)
            , "holder" Aeson..= holderOf tip
            , "content" Aeson..= renderContent (tipContent tip)
            ]
    decodeUtf8Lenient = Text.decodeUtf8With (\_ _ -> Just '?')
