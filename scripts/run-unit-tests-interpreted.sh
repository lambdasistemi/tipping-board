#!/usr/bin/env bash
set -euo pipefail
cd "$1"
id=$(ghc-pkg field z-cardano-tx-tools-z-tx-build id --simple-output)
exec ghc -e main -XGHC2021 -XDerivingStrategies -XLambdaCase -XOverloadedStrings -XStrictData \
  -hide-package base16 -package-id "$id" -isrc test/Main.hs
