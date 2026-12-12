# The minting policy

## Who this is for

You write tips and want to know what the chain asks of you, or you build a wallet or a reader and
need to know exactly what the tip asset policy accepts. The policy is one small Plutus V3 script
written in Aiken. It checks one thing, and everything it does not check is listed below.

- **Post** tips: the transaction donates the fee to the treasury once for each tip asset unit it
  mints, and the policy accepts it.
- **Burn** a tip: the transaction burns the unit and donates nothing, and the policy accepts it.
- **Post and burn together**: the burned units do not pay and do not offset anything.

```mermaid
flowchart LR
  tx["the transaction: what it mints under the policy, and its treasury donation"] --> units["units minted: the sum of the positive quantities"]
  units --> owed["owed: the fee times the units minted"]
  tx --> paid["paid: the treasury donation, nothing when the field is absent"]
  owed --> verdict{"paid at least owed?"}
  paid --> verdict
  verdict -- "yes" --> accepted["accepted"]
  verdict -- "no" --> refused["refused"]
```

## What the policy checks

The transaction's treasury donation is at least the fee times the number of tip asset units it
mints. A transaction with no donation field donates zero. The fee is the policy's only parameter: a
different fee is a different policy, so a different tip board.

## What the policy does not check

| Not checked | Why it is safe to leave out |
|---|---|
| The asset name: any name, any length, empty included | A tip is identified by its own output. The name is the hash of the target, computed by the command-line tool and by readers, and a reader ignores tips that do not check out |
| Where the minted units go, and whether their outputs carry a datum | How a reader counts outputs that bundle several units or hold one without a datum is settled by the command-line read, not by the policy, which cannot prevent such outputs |
| Units burned in the same transaction | A burn is free; it neither pays for units minted nor offsets their fee |
| The holder's authorization to edit, hand over or burn | Spending an output already needs its owner; no script of the tip board runs for those |

## Stories

The fee is written F. Each row is a vector that the Lean model emits and the compiled policy is
tested against.

| Story | Given | When | Then |
|---|---|---|---|
| Post one tip | fee F | mint 1 unit, donate F | accepted |
| Post one tip, overpaying | fee F | mint 1 unit, donate F + 7 | accepted |
| Post one tip, one lovelace short | fee F > 0 | mint 1 unit, donate F − 1 | refused |
| Post without a donation field | fee F > 0 | mint 1 unit, no donation | refused |
| Post three tips paying two fees | fee F > 0 | mint 3 units under three names, donate 2F | refused |
| Post three tips under one name | fee F | mint 3 units of one name, donate 3F | accepted |
| Burn a tip | any fee | burn 1 unit, no donation | accepted |
| Burn and post together | fee F | burn 2 units, mint 1, donate F | accepted; donating F − 1 is refused |
| A free tip board | fee 0 | mint any units, no donation | accepted |
| Any name | fee F | mint 1 unit named with any bytes (empty, short, 32 bytes), donate F | accepted |

The ledger presents a mint as a map by asset name, so three tips under one name arrive as one entry
of quantity 3. The policy counts the quantity, not the entry.

## How it is held to the model

```mermaid
flowchart TB
  lean["Lean: the verdict, its theorems, the agreement with the tip board step"] --> vectors["vectors: story and grid cases computed by the Lean driver"]
  vectors --> generated["generated Aiken tests"]
  generated --> policy["the compiled policy"]
  properties["Aiken property tests over quantities, donations and names"] --> policy
  policy --> blueprint["the blueprint: onchain/plutus.json"]
  mutants["mutants of the validator: each must fail a test"] --> generated
```

- **Lean** (`lean/TipBoard/Policy.lean`, `lean/TipBoard/PolicyGoals.lean`): the verdict of the
  policy for a fee, a mint and a donation, and the proofs that it accepts exactly when the donation
  covers the fee, that burning is free, that names are not judged, that a missing donation is a
  donation of nothing, that one entry of quantity n pays n fees, and that for every post and burn of
  the tip board model the verdict equals the model's fee verdict, including a post whose tips share
  an asset name. The mutant ledger has one edit per guard of the policy, each killed by a theorem.
- **Vectors**: the driver emits the stories and a grid over fees, quantities and donations as JSON,
  and `scripts/generate-policy-vectors.mjs` writes them as the Aiken test module
  `onchain/validators/tip_asset_vectors.ak`. The check fails when the committed module differs from
  the regenerated one.
- **Aiken** (`onchain/`, Plutus V3, standard library v2.2.0): the validator `tip_asset`, parameterized
  by the fee, reads the transaction's mint under its own policy id and its `treasury_donation`.
  Property tests cover quantities, donations and names beyond the grid.
- **Blueprint**: `onchain/plutus.json` is committed, and the check fails when `aiken build` does not
  reproduce it byte for byte.
- **Mutants of the validator**: `scripts/check-policy-mutants.mjs` applies ten single edits (an
  accepted equal donation turned refused, burned units counted, the donation ignored, the fee charged
  once, an entry counted as one unit, and others) and requires each to fail a test.

One command runs all of it: `nix run .#policy-check`.

## What it costs

Execution units as `aiken check` reports them for a post that pays exactly the fee, under one
distinct asset name per tip. The test rows include building the transaction's mint, which a ledger
supplies for free, so the policy's own cost is the test row minus the setup row.

| Tips posted | Memory, test | Memory, setup | Memory, policy | CPU steps, test | CPU steps, setup | CPU steps, policy |
|---|---|---|---|---|---|---|
| 1 | 63.52 K | 19.80 K | 43.72 K | 20.00 M | 5.80 M | 14.20 M |
| 3 | 146.75 K | 92.79 K | 53.96 K | 43.76 M | 26.30 M | 17.46 M |
| 10 | 669.80 K | 579.94 K | 89.86 K | 191.90 M | 163.04 M | 28.86 M |

Costs on a network and the reference scripts that carry the policy are not part of this page.
