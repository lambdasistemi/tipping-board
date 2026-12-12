# Design: the tip board command-line tool

Part of issue 1. Contract: `spec.md` and `plan.md` in this folder. Model position: **Inside** — the commands realize
`TipBoard.stepFn` for the actions `post`, `edit`, `handOver` and `burn` (`lean/TipBoard/Model.lean`), and the read
realizes the model's `Board`. The Lean model, the policy and the simulator do not change.

## What is built on

| Piece | From | Used for |
|---|---|---|
| `singular-ledger-provider` | Singular `offchain/singular-ledger-provider` | `Session`, `OutputQuery` (`AtAddress`, `HoldingAsset`, `AtTxIn`), `history` with `HistoryRange`, `Bundle`, `Wallet`, `SessionIO` (`withLatest`, `outputsAt`, `parameters`, `validityUpper`) |
| `koios-ledger-provider` and `koios-http` | Singular | the one backend, chosen where the provider is opened (`Singular.Registry.Terminal.newCapabilities` over `ProviderSettings`: `--koios-url`, `--network-magic`, optional `--koios-token-file`, `--network-time`, the flag names Singular's own commands use) |
| `singular-registry` | Singular `offchain/lib` | `Blueprint` loading and `extractCompiledCode`, `applyIntParam`, and `Singular.State.Assemble` (`findPayer`, `assembleTransaction`, `windowFromTip`) which hands a `TxBuild` program to the transaction builder with the session's script evaluator |
| `cardano-tx-tools:tx-build` | cardano-tx-tools | `TxBuild` (`mint`, `payTo'`, `donateToTreasury`, `requireSignature`, `attachScript`, `collateral`, `validTo`, `build`) |
| `singular` and `devnet` executables | Singular flake, same revision as the Haskell pin | `wallet create`, `wallet sign`, `submit` and the development chain with its Koios-shaped provider, used by the journey only |

Singular is pinned in `offchain/cabal.project` (`source-repository-package`, three subdirectories) and as a flake input
at the same revision, with Singular's own `flake.lock` for the Haskell toolchain, so the dependency closure is the one
Singular builds. One check compares the two revisions.

## Layout

```
offchain/
  tip-board.cabal            library, executable tip-board, executable tip-board-fixture, test suite unit-tests
  cabal.project  flake.nix  nix/project.nix
  app/Main.hs                the command line, nothing else
  src/TipBoard/
    AssetName.hs             tipAssetName: blake2b-256 of the identifier's UTF-8 bytes
    Policy.hs                the committed blueprint applied to a fee: script, policy id; negative fee refused
    Counting.hs              what counts as one tip, over output shapes (pure)
    Read.hs                  the read: provider session -> outputs holding the asset -> Counting
    Changes.hs               the history of one asset after a height, each transaction classified (pure classifier)
    Transaction.hs           post, edit, hand-over, burn: each a TxBuild program over one session
    Bundle.hs                a built transaction as a Singular bundle (writer's claims, signers, deadline)
    Options.hs               the command line: parsers, address and output reference reading, rendering (no provider)
    Command.hs               running a command: the provider session, the bundle written, the submission
  fixture/Main.hs            the fixture executable: a counting bundle and an underpaid post, for the journey only
  data/plutus.json           a copy of onchain/plutus.json embedded at build time; offchain-check fails when they differ
  journey/scenarios/         the journey's own scenario files, in the simulator's format, played by the Lean driver
  test/                      unit and property tests
scripts/journey.mjs          the development chain journey (Node, as the repository's other scripts)
specs/003-command-line/      this folder
docs/command-line.md         the tool's page
```

Each module has one responsibility and depends only on modules earlier in the list. `Counting` and the classifier in
`Changes` are pure so a property test can drive them without a provider. The committed blueprint is embedded at build
time from a copy, `offchain/data/plutus.json`, which `offchain-check` compares byte for byte with `onchain/plutus.json`.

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

Every command acquires one session (`withLatest`), finds its payer (`findPayer`: an ada-only output of the signer's
address that funds the fee and secures the collateral; an address with none, or whose payment credential is a script, is
refused by name), builds with a `TxBuild` program through `assembleTransaction`, and hands the result to `Bundle`.
The validity upper bound is the tip's slot plus `--valid-for` seconds (default 3600) through `windowFromTip`; the bundle
records it as its deadline.

| Command | Inputs | Mint | Outputs | Required signer |
|---|---|---|---|---|
| `post` | the payer's funding output | `+K` of (policy, name), one unit per `--output`, redeemer `Constr 0 []` | K outputs, one per `--output ADDRESS=FILE`: that address, one unit, that file's bytes as the inline datum, minimum ada; change | the payer's payment key hash |
| `edit` | the tip output and the holder's funding output | none | the tip's value to the same address with the new inline datum; change | the holder's payment key hash |
| `hand-over` | as `edit` | none | the tip's value to ADDRESS with the old datum; change | the holder's payment key hash |
| `burn` | as `edit` | `-1` of (policy, name), same redeemer | none for the tip (its other value returns as change); no donation | the holder's payment key hash |

- `post` donates `D` (`donateToTreasury`). A donation below the fee times the number of outputs is refused by the tool
  before building, with the policy's own words ("the treasury donation is below the fee for the tips posted"); the
  script evaluation in the build would refuse it too, and the tool has no option to build such a post. Outputs of a post
  may share an address or a content; each output holds exactly one unit.
- `edit` and `hand-over` read the tip by `AtTxIn` and need no `--fee`: the tip's asset and quantity come from the
  output. `burn` takes `--fee N`: it applies the committed blueprint to N and refuses by name when that policy id is not
  the tip asset's, because the applied script is the witness a burn needs and an output carries only its hash. A
  reference that is not live is refused by name. The policy travels in the witness set, not as a reference script.
- A tip held at a script address is refused by name by `edit`, `hand-over` and `burn`. A tip held at a base address is
  held by its payment key, which is what signs.

## The bundle and `singular wallet sign`

`Bundle.hs` builds a `Singular.Registry.Bundle.Bundle` value with the library's own codec: version 1, command
`tip-board <command>`, the network magic of the provider, no state token, one transaction in the
`Unwitnessed Tx ConwayEra` envelope, identity = body hash, deadline = validity upper bound, effects = one line per claim
(`posts 3 units of <name-hex>`, `donates 1000000 lovelace`, `edits <txin>`). `bundleSigners` is the bech32 enterprise
address of the payment key that must sign (the poster, or the tip's holder), whatever the holder address's staking
part, because `singular wallet sign` requires its vault's own enterprise address among the signers; a bundle that
listed a base address would be refused for the rightful holder. The bundle is written with `encodeBundle` after
`checkBundle` accepts it, so a bundle the tool writes is one `wallet sign` accepts offline.

`tip-board submit BUNDLE --witnesses FILE...` delegates to Singular's submit planner and sender over the same files (`Singular.CLI.Submit`'s
library entry points), so `singular submit` and `tip-board submit` accept the same witness files. The journey runs
`singular wallet sign` and `singular submit` on every bundle and runs Singular's bundle inspection
(`BundleInspection`: balance, fee, integrity hash, collateral, validity) on each bundle the tool wrote; an inspection
failure fails the journey.

No command takes a key, a passphrase or a key file: the option parser has none, and a test enumerates the parser's
options and refuses any whose name mentions a key or passphrase.

## `changes`

`changes --fee N --about ID --since H` opens a session and reads `history (policyId, name) (HistoryRange (Just (H+1))
Nothing)` as a stream, block by block. The provider's range bounds are inclusive and the command lists blocks strictly
after H, so it asks from H+1; the unit test over a recorded range with a transaction at H requires that it is absent.
Each transaction in a block is classified from its own material (`HistoricalTransaction`): the mint of the asset
(positive: post; negative: burn), else the tip output it spends and the one it creates (holder differs: hand-over;
datum differs: edit). The output lists block height, transaction id, the kind, the holder and the content after. A
transaction that changes both holder and datum is listed as `other` with both facts. All targets at once is out of scope
(the provider reads history per asset). The property test over generated transactions requires that every kind,
burn included, is classified as itself.

## The journey and the model board

`scripts/journey.mjs` runs under `nix run .#journey-check`. It starts Singular's devnet with every wallet funded
(`--fund-address`; wallets from `singular wallet create` with a passphrase file in the journey's temporary directory,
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
- A model post with several outputs is one `post` with one `--output ADDRESS=FILE` per model output, in the move's
  order: each output's holder label gives its wallet's address and its content a file, so story 12's first move, two
  holders and two contents under one name, is one transaction.
- Evidence decides who signs: the wallets of `evidences[e].authorizes`. A move whose holder is not among them is
  attempted with the wrong vault and `wallet sign` must refuse (not among the signers); nothing is submitted and the
  board is `boards[b]`.
- An underpaid post is refused by the tool itself, and the journey checks the refusal names the policy's words. The
  ledger's refusal is exercised by the fixture: `tip-board-fixture underpaid` builds a one-output post with a donation
  below the fee through `Tx.build` with an evaluator callback that returns one fixed budget for every redeemer of the
  transaction and runs no script locally, so the build cannot stop on the policy's refusal and no CBOR is written by
  hand. The journey signs it with `singular wallet sign`, submits it with `singular submit`, requires the ledger's
  refusal, and requires the read to equal `boards[b]`. If `Tx.build` cannot accept such an evaluator, that is a
  question for the maintainers of the transaction builder, not a hand-built transaction.
- Stories played, each with its forks where the commands can express the move: 1 and 2 (post), 4 (underpaid), 6 (edit),
  7 (edit by a non-holder), 9 (hand over, the old holder refused, the new holder edits), 10 and 11 (burn, burn by a
  non-holder), 12 (two tips about one target), 13 (fee zero).
- **Changes:** the journey played for `changes` is a scenario file of its own, `journey/scenarios/`, in the simulator's
  format and outside its scenarios: a post, a hand-over, the old holder's refused edit, the new holder's edit, and the
  new holder's burn of the target's last tip, each with its evidence. `journey-check` runs the Lean driver on that
  folder (`lake exe tip-board-driver journey/scenarios`) and reads every expected board of the trace, the board after
  the last burn included, from the driver's output, as for any story. The refused edit shows what a wrong evidence
  does: the driver keeps the tip, and so must the read. After each submitted step the journey reads that step's block
  height from the provider's transaction information, an endpoint other than the asset history `changes` reads, then
  runs `changes --since H` for the height of each step and for the height before the post, and requires exactly the
  later steps, in order, each of its kind: post, hand-over, edit, burn. The query after the burn must list nothing.
- **Counting on chain:** `tip-board-fixture bundled` (the fixture executable, built from the same package and not installed
  with the tool) builds one bundle that moves two tip units into one output with the inline datum the fixture is asked for, and
  sends one further unit to an output with no datum. It is asked for the holder, asset name and content of a corpus
  post (story 1's); the journey signs and submits it like any bundle and compares the read with the corpus board that
  post produces, `boards[r.ok]`: the bundled output counts as the one tip, the datum-less output contributes nothing.
  The fixture records nothing the reader is compared against.
- **Mutants of the journey:** `journey.mjs --selftest` feeds the comparator reads taken from the corpus and then
  mutated reads (content changed, holder swapped, tip dropped, tip duplicated); each must fail. The check runs it before
  the chain starts. The unit tests carry the reader and history mutants below.

## Checks

| Check | Runs | Fails when |
|---|---|---|
| `offchain-check` | build with `-Wall -Werror`, fourmolu check, hlint, `unit-tests`, reader mutants | any of them; a mutant (units counted instead of outputs; datum-less outputs counted; the history range taken inclusive; burns dropped from the classifier) survives |
| `journey-check` | journey selftest, the Lean driver on the journey's scenario folder, then the chain journey | a read differs from the model board, a refusal does not come from the signer or ledger, a bundle fails Singular's inspection, a `changes` listing differs from the steps played |
| Docs build | strict MkDocs | a broken page or link |

Unit tests: hashing vectors; `countTips` property over output shapes; negative fee refused and fee zero accepted; the
policy id for fees 0, 1000000 and a third equals vectors produced by `aiken blueprint apply` and differs across fees;
`burn` refused when the fee's policy id is not the tip's; `classify` over generated transactions; the range handed to
the provider by `changes`; the bundle round trip (`decodeBundle . encodeBundle`, `checkBundle` accepts) and signers that
are enterprise addresses of the holder's payment key for a base-address holder; script-held tips refused by name; the
parser has no key or passphrase option. Mutants are applied by `scripts/check-reader-mutants.sh`: each must fail
`unit-tests`.

## Decisions within the contract

| Choice | Alternative not taken | Consequence |
|---|---|---|
| `edit` and `hand-over` take no `--fee` | require it | the tip output names its own asset |
| journey in Node | journey in Haskell | the journey drives the shipped binaries as a user does; the corpus is JSON |
| one provider session per command | several reads | one consistent view per command |
| tool refuses a below-fee post and has no option to build one | build it on request | the ledger refusal is exercised by the fixture, which builds outside the tool |
| block heights for the `changes` journey from the transaction-information endpoint | from the same history the command reads | the listing is checked against a second source |

## Limits

The read is unproved (the provider answers by asset without a proof); the journey runs on a development chain only;
the equality of boards covers the stories played, not every reachable board; a refusal by the tool (a tip that is not
live, nothing to post, a script-held tip) is not a chain refusal and is shown as the tool's.
