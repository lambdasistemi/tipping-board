#!/usr/bin/env bash
set -euo pipefail
dependencies=${1:?the staged dependencies of the policy project}
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" NO_COLOR=1 SHELL="$(command -v bash)"
mkdir -p "$HOME"

stage() {
  local destination=$1
  mkdir -p "$destination"
  cp -r onchain/. "$destination"
  chmod -R u+w "$destination"
  rm -rf "$destination/build"
  mkdir -p "$destination/build/packages"
  cp -r "$dependencies"/aiken-lang-* "$destination/build/packages/"
  cp "$dependencies/packages.toml" "$destination/build/packages/"
  chmod -R u+w "$destination"
}

aiken_run() {
  local directory=$1
  shift
  (cd "$directory" && script -qec "aiken $*" /dev/null </dev/null)
}

echo "vectors: regenerate from the Lean model"
(cd lean && lake build tip-board-driver >"$work/lake.log" 2>&1) || { cat "$work/lake.log" >&2; exit 1; }
(cd lean && lake exe tip-board-driver policy-vectors) >"$work/vectors.json"
node scripts/generate-policy-vectors.mjs <"$work/vectors.json" >"$work/vectors.ak"
if ! diff -u onchain/validators/tip_asset_vectors.ak "$work/vectors.ak"; then
  echo "the committed vectors module differs from the one the Lean model generates" >&2
  exit 1
fi
sed '0,/== True/s//== False/' onchain/validators/tip_asset_vectors.ak >"$work/edited.ak"
if cmp -s onchain/validators/tip_asset_vectors.ak "$work/edited.ak"; then
  echo "the drift control could not edit the vectors module" >&2
  exit 1
fi
if diff -q "$work/edited.ak" "$work/vectors.ak" >/dev/null; then
  echo "an edited vectors module went undetected" >&2
  exit 1
fi
echo "vectors: equal to the model; an edited copy is detected"

stage "$work/project"
echo "aiken check: generated vectors, property tests and costs"
aiken_run "$work/project" check | tee "$work/check.log"
if ! grep -qE 'Summary [0-9]+ checks, 0 errors' "$work/check.log"; then
  echo "aiken check did not report zero errors" >&2
  exit 1
fi

echo "blueprint: aiken build reproduces onchain/plutus.json"
aiken_run "$work/project" build >"$work/build.log"
if ! cmp onchain/plutus.json "$work/project/plutus.json"; then
  echo "onchain/plutus.json differs from the blueprint aiken build produces" >&2
  exit 1
fi

echo "mutants: every edit of the policy is caught by a failing test"
node scripts/check-policy-mutants.mjs "$work/project"
echo "policy check passed"
