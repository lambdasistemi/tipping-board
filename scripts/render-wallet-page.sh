#!/usr/bin/env bash
# usage: render-wallet-page.sh OUT
# Tool, not a guarantee: renders docs/wallet.md; the hosted check is the page comparison in the unit suite.
# Render the page of the wallet commands for `tip-board wallet` from the library the board
# links, into OUT. The page is written to a temporary file first, so a failure leaves OUT as it was.
set -euo pipefail
out=$1
scratch=$(mktemp)
trap 'rm -f "$scratch"' EXIT
ghc -package-id "$(ghc-pkg field z-cardano-wallet-tools-z-wallet id --simple-output)" \
  -XOverloadedStrings \
  -e 'import qualified Data.Text.IO as T' \
  -e 'import Cardano.Wallet.Tools.Wallet.Docs (walletDocs)' \
  -e 'T.putStr (walletDocs "tip-board wallet")' > "$scratch"
mv "$scratch" "$out"
trap - EXIT
