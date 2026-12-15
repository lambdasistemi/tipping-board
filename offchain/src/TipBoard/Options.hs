{- |
Module      : TipBoard.Options
Description : The command line of the tip board
License     : Apache-2.0

The board's own commands as @opt-env-conf@ settings, and the wallet
command tree of cardano-wallet-tools mounted under @wallet@. The
provider of a board command is read through the shared wallet
settings: the flag, the @CWT_*@ variable and the key of the wallet
configuration file are the same as for every wallet command.
-}
module TipBoard.Options
    ( Command (..)
    , commandParser
    , boardMount
    , boardSummary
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
import Cardano.Wallet.Tools.Wallet
    ( ProviderSettings
    , WalletCommand
    , WalletMount (..)
    , defaultWalletMount
    , walletParser
    , walletSummary
    , withWalletSettings
    )
import Cardano.Wallet.Tools.Wallet.Settings (providerSettingsParser)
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
import OptEnvConf
    ( Parser
    , auto
    , command
    , commands
    , help
    , hidden
    , long
    , many
    , maybeReader
    , metavar
    , option
    , reader
    , setting
    , str
    , value
    )
import Singular.Registry.Wallet (bech32Address)
import Text.Read (readMaybe)
import TipBoard.Changes (Change (..), Kind (..), renderKind)
import TipBoard.Counting (Content (..), Tip (..))

data Command
    = ShowPolicy Integer
    | Post
        ProviderSettings
        Integer
        Text
        [(Text, FilePath)]
        Integer
        Text
        FilePath
        Integer
    | Edit ProviderSettings Integer Text FilePath FilePath Integer
    | HandOver ProviderSettings Integer Text Text FilePath Integer
    | Burn ProviderSettings Integer Text FilePath Integer
    | Read ProviderSettings Integer Text
    | Changes ProviderSettings Integer Text Word64
    | Wallet WalletCommand
    deriving stock (Eq, Show)

-- | How the wallet tree is invoked from the tip board.
boardMount :: WalletMount
boardMount =
    defaultWalletMount{mountInvocation = "tip-board wallet"}

-- | What the tip board is for, in one line.
boardSummary :: String
boardSummary =
    "Post, edit, hand over and burn tips about identifiers, and read them"

feeParser :: Parser Integer
feeParser =
    setting
        [ option
        , long "fee"
        , reader auto
        , metavar "N"
        , help "the fee in lovelace of the tip board whose policy applies"
        ]

aboutParser :: Parser Text
aboutParser =
    Text.pack
        <$> setting
            [ option
            , long "about"
            , reader str
            , metavar "ID"
            , help "the identifier the tips are about"
            ]

bundleParser :: Parser FilePath
bundleParser =
    setting
        [ option
        , long "bundle"
        , reader str
        , metavar "OUT"
        , help "where the unsigned bundle is written, to be signed offline"
        ]

tipParser :: Parser Text
tipParser =
    Text.pack
        <$> setting
            [ option
            , long "tip"
            , reader str
            , metavar "TXIN"
            , help "the tip output, as TXID#INDEX"
            ]

validForParser :: Parser Integer
validForParser =
    setting
        [ option
        , long "valid-for"
        , reader auto
        , metavar "SECONDS"
        , value 3600
        , help "how long the bundle's transaction stays valid"
        ]

{- | One tip or more: the first @--output@ is required and shown, the
others are read the same and not shown again.
-}
outputsParser :: Parser [(Text, FilePath)]
outputsParser = (:) <$> output [] <*> many (output [hidden])
  where
    output extra =
        setting $
            [ option
            , long "output"
            , reader (maybeReader splitOutput)
            , metavar "ADDRESS=FILE"
            , help
                "one tip, required, given once for each tip: the address that holds it and the file holding its content"
            ]
                <> extra
    splitOutput spelled =
        case break (== '=') spelled of
            (address, '=' : file)
                | not (null address) && not (null file) ->
                    Just (Text.pack address, file)
            _ -> Nothing

-- | A board command that reads the chain, with the shared settings.
shared :: Parser a -> Parser a
shared = withWalletSettings boardMount

commandParser :: Parser Command
commandParser =
    commands
        [ command
            "policy"
            "print the policy id and script for a fee"
            (ShowPolicy <$> feeParser)
        , command
            "post"
            "post tips about an identifier"
            ( shared $
                Post
                    <$> providerSettingsParser
                    <*> feeParser
                    <*> aboutParser
                    <*> outputsParser
                    <*> setting
                        [ option
                        , long "donation"
                        , reader auto
                        , metavar "D"
                        , help "lovelace donated to the treasury"
                        ]
                    <*> ( Text.pack
                            <$> setting
                                [ option
                                , long "wallet-address"
                                , reader str
                                , metavar "A"
                                , help
                                    "the address that funds the post and whose wallet signs it"
                                ]
                        )
                    <*> bundleParser
                    <*> validForParser
            )
        , command
            "edit"
            "replace the content of a tip you hold"
            ( shared $
                Edit
                    <$> providerSettingsParser
                    <*> feeParser
                    <*> tipParser
                    <*> setting
                        [ option
                        , long "content"
                        , reader str
                        , metavar "FILE"
                        , help "the file holding the new content"
                        ]
                    <*> bundleParser
                    <*> validForParser
            )
        , command
            "hand-over"
            "give a tip you hold to another address"
            ( shared $
                HandOver
                    <$> providerSettingsParser
                    <*> feeParser
                    <*> tipParser
                    <*> ( Text.pack
                            <$> setting
                                [ option
                                , long "to"
                                , reader str
                                , metavar "ADDRESS"
                                , help "the address that holds the tip afterwards"
                                ]
                        )
                    <*> bundleParser
                    <*> validForParser
            )
        , command
            "burn"
            "burn a tip you hold"
            ( shared $
                Burn
                    <$> providerSettingsParser
                    <*> feeParser
                    <*> tipParser
                    <*> bundleParser
                    <*> validForParser
            )
        , command
            "read"
            "list the tips about an identifier; the answer is not proved"
            ( shared $
                Read
                    <$> providerSettingsParser
                    <*> feeParser
                    <*> aboutParser
            )
        , command
            "changes"
            "list what happened to the tips about an identifier"
            ( shared $
                Changes
                    <$> providerSettingsParser
                    <*> feeParser
                    <*> aboutParser
                    <*> setting
                        [ option
                        , long "since"
                        , reader (maybeReader sinceHeight)
                        , metavar "HEIGHT"
                        , help "list changes in blocks strictly after this height"
                        ]
            )
        , command
            "wallet"
            walletSummary
            (Wallet <$> walletParser boardMount)
        ]

sinceHeight :: String -> Maybe Word64
sinceHeight spelled = do
    height <- readMaybe spelled
    if height < maxBound then Just height else Nothing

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
