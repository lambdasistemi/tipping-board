# The tip asset minting policy

Part of issue 1. Builds on the accepted tip board model (`specs/001-tip-board`, `lean/TipBoard`).

## What a user gets

A writer posts tips on Cardano by minting tip assets under one policy: the transaction donates the fee to the
treasury for each tip asset it mints, and the policy refuses it otherwise. A holder burns a tip without paying
anything. Nothing else is checked on chain.

## Decisions (2026-12-12)

- The policy checks one thing: the transaction's `treasury_donation` is at least the fee times the number of tip
  asset units it mints. A transaction with no donation field donates zero.
- Units burned in the same transaction are free; they neither pay nor offset the fee for units minted.
- The asset name is not checked: any name, any length. The hash of the target identifier (blake2b-256 of its bytes)
  is computed by the command-line tool and by readers.
- Where minted units go, and whether their outputs carry a datum, is not checked. How a reader counts outputs that
  bundle several units or hold one without a datum is checked with the command-line read.
- The fee is the policy's only parameter. A different fee is a different policy id, so a different tip board.

## Stories

| Story | Given | When | Then |
|---|---|---|---|
| Post one tip | fee F | mint 1 unit, donate F | accepted |
| Post one tip, overpaying | fee F | mint 1 unit, donate F + 7 | accepted |
| Post one tip, one lovelace short | fee F > 0 | mint 1 unit, donate F − 1 | refused |
| Post without a donation field | fee F > 0 | mint 1 unit, no donation | refused |
| Post three tips paying two fees | fee F > 0 | mint 3 units (any names), donate 2F | refused |
| Post three tips under one name | fee F | mint 3 units of one name, donate 3F | accepted |
| Burn a tip | any fee | burn 1 unit, no donation | accepted |
| Burn and post together | fee F | burn 2 units, mint 1, donate F | accepted; donate F − 1: refused |
| A free tip board | fee 0 | mint any units, no donation | accepted |
| Any name | fee F | mint 1 unit named with any bytes (empty, short, 32 bytes), donate F | accepted |

## Invariants

- **Posting pays the fee:** the policy accepts a mint exactly when the donation is at least the fee times the units
  minted.
- **Burning is free:** a transaction that only burns is accepted whatever its donation.
- **Names are not judged:** the verdict does not depend on the asset names.
- **The policy agrees with the model:** for every post and burn of the tip board model, the policy's verdict on the
  mint it makes equals the model's fee verdict.
- **The compiled policy agrees with the Lean:** every vector the Lean emits has the same verdict in the compiled
  policy.

## Out of scope

The command-line tool, network deployment, reference scripts and costs on a network; discovery.
