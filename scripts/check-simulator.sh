#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
node simulator/tip-board-build.mjs --check
node simulator/tip-board-trace-gate.mjs --selftest
node simulator/tip-board-scenario-gate.mjs --selftest
node lean/tip-board-mutants-ledger.mjs --check
