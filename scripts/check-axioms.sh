#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../lean"
goals=${GOALS:-"TipBoard/Goals.lean TipBoard/PolicyGoals.lean"}
probe=$(mktemp --suffix=.lean)
imports=$(mktemp)
prints=$(mktemp)
out=$(mktemp)
trap 'rm -f "$probe" "$imports" "$prints" "$out"' EXIT
count=0
for goal in $goals; do
  module=$(echo "${goal%.lean}" | tr / .)
  names=$(grep -oE '^theorem [A-Za-z0-9_.]+' "$goal" | awk '{print $2}')
  found=$(printf '%s\n' "$names" | grep -c . || true)
  if [ "$found" -eq 0 ]; then
    echo "no theorem found in $goal" >&2
    exit 1
  fi
  count=$((count + found))
  echo "import $module" >>"$imports"
  while read -r n; do echo "#print axioms TipBoard.$n" >>"$prints"; done <<<"$names"
done
cat "$imports" "$prints" >"$probe"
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
