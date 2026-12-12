# Plan: the tip asset minting policy

## Model position

Inside: extends `lean/TipBoard` with the policy's view of a transaction and proves it agrees with `stepFn`'s fee
guard (`Model.lean` `stepFn`, `.post` and `.burn`). `stepFn` and the existing theorems do not change.

## Layers

1. **Lean** (`lean/TipBoard/Policy.lean`, theorems in `lean/TipBoard/PolicyGoals.lean`):
   - a mint as a list of (asset name, signed quantity), a donation as an optional natural number;
   - `unitsMinted` (sum of positive quantities) and the decidable `policyAccepts fee mint donation`;
   - theorems for each invariant of the spec, including agreement with `stepFn` for every post and burn;
   - mutants for the policy guard added to the mutant ledger.
2. **Vectors**: the Lean driver emits the policy cases (stories plus a grid over fee, quantities and donation) as
   JSON; a generator writes an Aiken test module from them. A check fails when the committed module differs from the
   regenerated one.
3. **Aiken** (`onchain/`, Plutus V3, stdlib v2.2.0, compiler pinned in the flake):
   a minting validator parameterized by the fee, reading `treasury_donation` and the mint under its own policy id;
   tests generated from the vectors plus property tests over quantities and donations; the blueprint
   (`onchain/plutus.json`) committed, with a check that `aiken build` reproduces it byte for byte.
4. **Docs**: a page on the minting policy (what it checks, what it does not, the execution units it costs for 1, 3
   and 10 tips as `aiken check` reports them), linked from the home, design and model pages.

## Checks (CI)

- `nix run .#lean-check` (existing), `nix run .#simulator-check` (existing, unchanged result).
- `nix run .#policy-check` (new hosted job "Minting policy"): vectors regenerate equal, `aiken check` passes, the
  blueprint reproduces.
- Docs build (existing workflow).

## Checkpoints

1. Lean statements (theorems may be `sorry`), reviewed before proofs.
2. Pre-push: proofs, vectors, Aiken, docs.
