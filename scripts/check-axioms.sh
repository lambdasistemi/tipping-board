#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../lean"
goals=${GOALS:-TipBoard/Goals.lean}
names=$(grep -oE '^theorem [A-Za-z0-9_.]+' "$goals" | awk '{print $2}')
count=$(printf '%s\n' "$names" | grep -c .)
if [ "$count" -eq 0 ]; then
  echo "no theorem found in $goals" >&2
  exit 1
fi
probe=$(mktemp --suffix=.lean)
out=$(mktemp)
trap 'rm -f "$probe" "$out"' EXIT
{
  echo 'import TipBoard.Goals'
  while read -r n; do echo "#print axioms TipBoard.$n"; done <<<"$names"
} >"$probe"
lake env lean "$probe" >"$out" 2>&1 || { cat "$out" >&2; exit 1; }
reported=$(grep -c "depends on axioms\|does not depend on any axioms" "$out" || true)
if [ "$reported" -ne "$count" ]; then
  echo "expected $count axiom reports, found $reported" >&2
  cat "$out" >&2
  exit 1
fi
bad=$(grep "depends on axioms" "$out" | sed 's/.*depends on axioms: \[\(.*\)\]/\1/' | tr ',' '\n' | sed 's/^ *//' | grep -v -x -E 'propext|Classical.choice|Quot.sound' || true)
if [ -n "$bad" ]; then
  echo "a theorem depends on an axiom outside propext, Classical.choice and Quot.sound:" >&2
  printf '%s\n' "$bad" | sort -u >&2
  exit 1
fi
echo "axioms: $count theorems depend only on the standard axioms"
