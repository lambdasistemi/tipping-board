# Plan: the tip board command-line tool

## Model position

Inside: the commands realize `stepFn`'s post, edit, hand-over and burn (`lean/TipBoard/Model.lean`); the read realizes
the model's board. The Lean model and the policy do not change.

## Layers

1. **Haskell package** `offchain/` (GHC and conventions of the `haskell` skill, Nix flake, fourmolu, hlint):
   a library (asset name hashing, transaction building per command, the read and its counting, the bundle writer) and
   the `tip-board` executable. Dependencies: Singular at main (`singular-ledger-provider`, `koios-ledger-provider`, and
   the bundle format from `singular-registry`), pinned in `cabal.project` and the flake.
2. **Unit and property tests**: hashing vectors; the counting rule over generated output shapes (units, datum present
   or absent); the negative fee refused; the policy id equal to the committed blueprint's for a fee.
3. **Development chain journey**: Singular's devnet (with its Koios-shaped provider) runs every story of the spec;
   each signed with a vault through `singular wallet sign`; after each step `read` is mapped to the model board and
   compared with the Lean driver's board for the same story (the corpus, not hand-typed expectations).
4. **Docs**: a page for the tool (install, every command, the bundle-sign-submit flow, what is unproved), linked from
   the home page.

## Checks (CI)

- Existing: `lean-check`, `simulator-check`, `policy-check`, docs build.
- New, CI change in this ticket: `nix run .#offchain-check` (build, format, hlint, unit and property tests) and
  `nix run .#journey-check` (the development chain journey), each its own hosted job, in the Build Gate's build list
  and the ruleset.

## Checkpoints

1. Plan of modules and the journey's mapping to the model board (a short design note in the PR), reviewed before code.
2. Pre-push: tool, tests, journey, docs.
