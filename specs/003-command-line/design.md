# Design: the tip board command-line tool

Part of issue 1. Contract: `spec.md` and `plan.md` in this folder. Model position: **Inside** — the commands realize
`TipBoard.stepFn` for the actions `post`, `edit`, `handOver` and `burn` (`lean/TipBoard/Model.lean`), and the read
realizes the model's `Board`. The Lean model, the policy and the simulator do not change.

## What is built on

| Piece | From | Used for |
|---|---|---|
| `singular-ledger-provider` | Singular `offchain/singular-ledger-provider` | `Session`, `OutputQuery` (`AtAddress`, `HoldingAsset`, `AtTxIn`), `history` with `HistoryRange`, `Bundle`, `Wallet`, `SessionServices` (`parameters`, `evaluateTx`, `validityUpper`) |
| `koios-ledger-provider` and `koios-http` | Singular | the one backend, chosen where the provider is opened (`Singular.Registry.Terminal.newCapabilities` over `ProviderSettings`: URL, network magic, optional token file, time directory) |
| `singular-registry` | Singular `offchain/lib` | `Blueprint` loading, `applyIntParam`, `extractScriptHash`, `extractCompiledCode` |
| `cardano-tx-tools:tx-build` | cardano-tx-tools | `TxBuild` (`spend`, `mint`, `payTo'`, `donateToTreasury`, `requireSignature`, `attachScript`, `collateral`, `validTo`, `build`) |
| `singular` and `devnet` executables | Singular flake, same revision as the Haskell pin | `wallet create`, `wallet sign`, `submit` and the development chain with its Koios-shaped provider, used by the journey only |

Singular is pinned in `offchain/cabal.project` (`source-repository-package`, `subdir: offchain`) and as a flake input
at the same revision; one check compares the two, as cardano-keri's `singular-pin-agreement` does. The Haskell build
is haskell.nix, GHC 9.12, CHaP, the constraint set and native-library overrides copied from cardano-keri's
`offchain/flake.nix` and `cabal.project`, which build the same Singular closure.

## Layout

```
offchain/
  tip-board.cabal            library, executable tip-board, executable tip-board-fixture, test suite unit-tests
  cabal.project  flake wiring (nix/)  fourmolu.yaml
  app/Main.hs                the command line, nothing else
  src/TipBoard/
    AssetName.hs             tipAssetName: blake2b-256 of the identifier's UTF-8 bytes
    Policy.hs                the committed blueprint applied to a fee: script, policy id; negative fee refused
    Counting.hs              what counts as one tip, over output shapes (pure)
    Read.hs                  the read: provider session -> outputs holding the asset -> Counting
    Changes.hs               the history of one asset since a height, each transaction classified (pure classifier)
    Transaction.hs           post, edit, hand-over, burn: each a TxBuild program over one session
    Bundle.hs                a built transaction as a Singular bundle (writer's claims, signers, deadline)
    Command.hs               option parsing, refusals, rendering
  test/                      unit and property tests
scripts/journey.mjs          the development chain journey (Node, as the repository's other scripts)
specs/003-command-line/      this folder
docs/command-line.md         the tool's page
```

Each module has one responsibility and no dependency on a later one in the list. `Counting` and the classifier in
`Changes` are pure so a property test can drive them without a provider.

## Names, content, counting

- Asset name of an identifier: `blake2b_256(utf8 bytes of ID)`, 32 bytes, the same function for `post`, `read` and
  `changes`. Hashing vectors from an independent implementation are committed.
- Tip content is the inline datum: the Plutus data `B` holding the content file's bytes (the ledger chunks bytes over
  64 for us). The read shows the bytes as UTF-8 text when valid and as hex otherwise; an inline datum that is not `B`
  still counts and is shown as its CBOR hex.
- **One tip** = one live output that holds the tip asset (quantity at least one) and carries an inline datum, whatever
  its unit count. Outputs holding the asset with no datum or a datum hash are ignored. `Counting.countTips` takes the
  outputs `HoldingAsset` returns and returns the tips; the property test generates outputs over quantity (1 to many),
  datum (none, hash, inline `B`, inline other), extra assets and addresses, and checks the result against a
  specification written beside the test as a comprehension over the generated shapes.
- `read` is `outputs (HoldingAsset (policyId fee, name))` in one session, so the answer is one consistent view.

## How each command builds its transaction

Every command acquires one session (`withLatest`), reads protocol parameters, the wallet's outputs and what it
spends, builds with `TxBuild`, lets `build` balance and evaluate, and hands the result to `Bundle`. Fee payment and
change use the holder's own ada-only outputs (outputs holding any asset are never spent for the fee); with none, the
command refuses by name. Collateral is one such output. The validity upper bound is the tip's slot plus
`--valid-for` seconds (default 3600) through `validityUpper`; the bundle records it as its deadline.

| Command | Inputs | Mint | Outputs | Required signer |
|---|---|---|---|---|
| `post` | the wallet address's ada-only outputs | `+K` of (policy, name), redeemer `Constr 0 []` | K outputs to the wallet address, each one unit with the content as inline datum and its minimum ada; change | the wallet's key hash |
| `edit` | the tip output and the holder's ada-only outputs | none | the tip's value to the same address with the new inline datum; change | the holder's key hash (the tip output's address, which must be a key address) |
| `hand-over` | as `edit` | none | the tip's value to ADDRESS with the old datum; change | the holder's key hash |
| `burn` | as `edit` | `-1` of (policy, name), same redeemer | none for the tip (its other value returns as change); no donation | the holder's key hash |

- `post` donates `D` (`donateToTreasury`). A donation below the fee is refused by the tool before building, naming the
  fee and the donation, unless `--force-donation` is given. With it the script cannot be evaluated, so each redeemer
  carries a fixed budget (half the protocol's per-transaction maximum), the bundle says so in its claims, and the
  ledger's refusal at submission is the proof the policy is enforced.
- `edit`, `hand-over` and `burn` read the tip by `AtTxIn`; the tip's policy id, asset name and quantity come from the
  output itself, so these commands need no `--fee` and no identifier. A reference that is not live is refused by name.
- The reference script option is not used: the policy is a small script and travels in the witness set.

## The bundle and `singular wallet sign`

`Bundle.hs` builds a `Singular.Registry.Bundle.Bundle` value with the library's own codec: version 1, command
`tip-board <command>`, the network magic of the provider, no state token, `bundleSigners` = the holder's bech32
address, one transaction in the `Unwitnessed Tx ConwayEra` envelope, identity = body hash, deadline = validity upper
bound, effects = one line per claim (`posts 3 units of <name-hex>`, `donates 1000000 lovelace`, `edits <txin>`). It is
written with `encodeBundle` and checked with `checkBundle` before the file is written, so a bundle the tool writes is
one `wallet sign` accepts offline. `tip-board submit` delegates to Singular's submit planner and sender over the same
files (`Singular.CLI.Submit`'s library entry points), so `singular submit` and `tip-board submit` accept the same
witness files. The journey runs `singular wallet sign` and `singular submit` on every bundle and runs Singular's
bundle inspection (`BundleInspection`: balance, fee, integrity hash, collateral, validity) on each bundle the tool
wrote; an inspection failure fails the journey.

No command takes a key, a passphrase or a key file: the option parser has none, and a test enumerates the parser's
options and refuses any whose name mentions a key or passphrase.

## `changes`

`changes --fee N --about ID --since H` opens a session and reads `history (policyId, name) (HistoryRange (Just H)
Nothing)` as a stream, block by block. Each transaction in a block is classified from its own material
(`HistoricalTransaction`): the mint of the asset (positive: post; negative: burn), else the tip output it spends and
the one it creates (holder differs: hand-over; datum differs: edit). The output lists block height, transaction id,
the kind, the holder and the content after. A transaction that does both a holder change and a datum change is listed
as `other` with both facts. All targets at once is out of scope (the provider reads history per asset).

## The journey and the model board

`scripts/journey.mjs` runs under `nix run .#journey-check`. It starts Singular's devnet with every wallet funded
(`--fund-address`, wallets from `singular wallet create` with a passphrase file in the journey's temporary directory,
development chain only), then plays stories from `simulator/tip-board-corpus.json`, the Lean driver's output that
`simulator-check` already proves current. Nothing about the model is typed in the journey.

- **Allocate while acting, look up while observing, refuse the unknown.** The corpus names holders by 28-byte key hash
  labels, tips by model `ref` and targets by `hash-of-X` names. Each holder label gets a wallet when its first step
  runs; each model target name gets a real identifier unique to the story (`<story slug>/<X>`), so its real asset name
  is the hash of that identifier; each model ref gets the output reference the post created, and an edit or hand-over
  rebinds the ref to the new output. A read that returns an output the journey did not allocate fails the journey.
- A corpus cell is `{b, e, m, p, r}`: board `b` before, evidence `e` (which holders sign), move `m`, parameters `p`
  (the fee), result `r`. After each cell the journey runs `read` for every target of the story, maps each tip to
  (ref, holder label, model name, content) and compares the list, in ref order, with `boards[r.ok]` (or with
  `boards[b]` when `r` is an error): equality is the check.
- Evidence decides who signs: the wallets of `evidences[e].authorizes`. A move whose holder is not among them is
  attempted with the wrong vault and `wallet sign` must refuse (not among the signers); nothing is submitted and the
  board is `boards[b]`.
- An underpaid post is built with `--force-donation`, signed and submitted; `singular submit` reports the ledger's
  refusal; the board is `boards[b]`.
- Stories played, each with its forks where the commands can express the move: 1 and 2 (post), 4 (underpaid), 6 (edit),
  7 (edit by a non-holder), 9 (hand over, the old holder refused, the new holder edits), 10 and 11 (burn, burn by a
  non-holder), 12 (two tips about one target), 13 (fee zero). Changes: story 9's target is queried with `changes
  --since` each height reached, and the output must list exactly the steps after it.
- **Counting on chain:** the fixture executable `tip-board-fixture` (not shipped in the package's installed tools)
  builds one bundle that moves two tip units into one output and sends one unit to an output with no datum. It is
  signed and submitted like any bundle. The expected read is what the fixture built (a record the fixture writes, not
  the reader's answer): the bundled output counts once, the datum-less output not at all.
- **Mutant of the journey:** `journey.mjs --selftest` feeds the comparator reads taken from the corpus and then
  mutated reads (content changed, holder swapped, tip dropped, tip duplicated); each must fail. The check runs it
  before the chain starts. A second mutant is real: the unit tests carry the counting mutants below.

### Open points for the model

- A model post may hand outputs to several holders in one step (story 12's first move: two outputs, two holders,
  one name). `post` takes one wallet address, so that move is not one command. Until decided, the journey plays such a
  move as one `post` per holder, compares the board after the whole move, and states that atomicity is not shown. The
  alternatives are a repeatable address option on `post` or leaving story 12's first step out.
- The model's boards have no datum-less or bundled outputs: the counting story is governed by the specification's
  counting rule, not by a Lean board.

## Checks

| Check | Runs | Fails when |
|---|---|---|
| `offchain-check` | build with `-Wall -Werror`, fourmolu check, hlint, `unit-tests`, counting and refusal mutants | any of them; a counting mutant (units counted instead of outputs; datum-less outputs counted) survives |
| `journey-check` | journey selftest, then the chain journey | a read differs from the model board, a refusal does not come from the signer or ledger, a bundle fails Singular's inspection |
| Docs build | strict MkDocs | a broken page or link |

Unit tests: hashing vectors; `countTips` property over output shapes; negative fee refused and fee zero accepted; the
policy id for fees 0, 1000000 and a fee beside it equals vectors produced by `aiken blueprint apply` and differs
across fees; `classify` over generated transactions; the bundle round trip (`decodeBundle . encodeBundle`,
`checkBundle` accepts); the parser has no key or passphrase option. Mutants of the reader are applied by
`scripts/check-reader-mutants.sh` (counts units; counts datum-less; ignores the datum): each must fail `unit-tests`.

## Decisions within the contract

| Choice | Alternative not taken | Consequence |
|---|---|---|
| `edit`, `hand-over`, `burn` take no `--fee` | require it | the tip output names its own policy and asset |
| journey in Node | journey in Haskell | the journey drives the shipped binaries as a user does; the corpus is JSON |
| one provider session per command | several reads | one consistent view per command |
| tool refuses a below-fee post unless forced | always build | the ledger refusal is reached only by choice, and tested |

## Limits

The read is unproved (the provider answers by asset without a proof); the journey runs on a development chain only;
the equality of boards covers the stories played, not every reachable board; a refusal by the tool (a tip that is not
live, nothing to post) is not a chain refusal and is shown as the tool's.
