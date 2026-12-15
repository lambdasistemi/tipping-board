#!/usr/bin/env bash
set -euo pipefail
cd "$1"
id() { ghc-pkg field "$1" id --simple-output; }
# The two public sublibraries of cardano-wallet-tools share one package name, so ghc
# exposes only the last one given in full: the ledger one is exposed for the modules the
# tip board imports from it.
exec ghc -e "hspec unitSpec" -XGHC2021 -XDerivingStrategies -XLambdaCase -XOverloadedStrings -XStrictData \
  -hide-package base16 \
  -package-id "$(id z-cardano-tx-tools-z-tx-build)" \
  -package-id "$(id z-cardano-wallet-tools-z-wallet)" \
  -package-id "$(id z-cardano-wallet-tools-z-ledger) (Cardano.Wallet.Tools.Ledger.Bundle, Cardano.Wallet.Tools.Ledger.Envelope)" \
  -isrc -itest test/Main.hs
