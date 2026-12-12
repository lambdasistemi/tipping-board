#!/usr/bin/env bash
set -euo pipefail
cd offchain
fourmolu -m check $(find src app test fixture -name "*.hs")
hlint src app test fixture
