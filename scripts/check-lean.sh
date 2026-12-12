#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
cd lean
log=$(mktemp)
trap 'rm -f "$log"' EXIT
lake build 2>&1 | tee "$log"
if grep -q "declaration uses 'sorry'" "$log"; then
  echo "the Lean model has a declaration that uses 'sorry'" >&2
  exit 1
fi
cd ..
bash scripts/check-axioms.sh
