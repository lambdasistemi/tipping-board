# Functions (new or changed signatures only)

- `commandParser :: Parser Command` (opt-env-conf), including `wallet`.
- `boardMount :: WalletMount` with invocation `tip-board wallet`.
- `run :: Command -> IO ()` for board commands; the wallet command runs through the library's
  `runWallet boardMount backend command`.
- `bundleOf :: Word32 -> Text -> Addr -> [Text] -> ConwayTx -> Bundle` returning the wallet
  library's bundle.
