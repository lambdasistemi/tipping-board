# The tip board: where it lives and what the model covers (#1)

## Where the tip board lives

The tip board is one minting policy. There is no holding script. A tip is an output in its holder's
own wallet holding one tip asset, whose name is the full hash of the target identifier, with the
tip's opaque content as its inline datum (for a KERI OOBI tip: target, URL, date).

| step | on chain | what is checked there |
|---|---|---|
| post | the tip board policy mints one or more tip assets | the transaction's `treasury_donation` is at least the fee for each tip asset minted |
| edit | an ordinary wallet transaction recreates the output with a new datum | nothing by the tip board; the ledger requires the holder's authorization to spend |
| hand over | an ordinary wallet transaction sends the output to another wallet | nothing by the tip board; the ledger requires the holder's authorization |
| burn | the policy burns the tip asset | nothing beyond the ledger's spending rule; any holder may burn, with no fee |

The chain does not interpret the content, or check that it names the identifier whose hash is the
asset name.

## Design choices and their reasons

- **No registry, no uniqueness.** A tip is an unverified claim that its reader checks against what it
  fetches, so a registry's uniqueness and ordering would buy nothing. Several tips about one target
  are harmless.
- **The asset name is the target's full hash**, so one asset query finds every tip about a target,
  with no list of writers.
- **Tips live in wallets**, so writers never contend for a shared output and no script runs on edits.
- **The fee goes to the treasury** as the transaction's donation, so posting has a price without a
  deposit to account for or refund.

## What the Lean model covers

- The state: a finite collection of tips, each identified by its output, with its holder, asset name
  and content.
- The steps post (one or many), edit, hand over and burn, with a named refusal for every failed check.
- The asset name and the content as opaque values the tip board stores and never judges.
- The fee as a deployment parameter, and the treasury donation a post must carry.
- The holder's authorization as an evidence premise: the model records that the ledger's spending
  check passed, never restates signatures.

## What the Lean model does not cover

- The bytes: CBOR datums, asset-name encoding, the hash function, signatures.
- Minimum ADA and transaction fees.
- Wallet outputs that bundle several tip asset units, or hold one without an inline datum: the
  policy cannot prevent them.
- What the content means (an OOBI's URL, target and date), what a URL serves, and how a reader
  parses, ranks and acts on tips. These are off chain and outside the tip board's design. What counts
  as one tip (one per output carrying an inline datum) is part of the design.
- Discovery: the ledger provider that answers "every unspent output holding this tip asset" with
  inclusion and completeness proofs (Lockness work, not yet delivered). The tip board puts nothing on
  chain for it.

## Decisions (2026-12-11 and 2026-12-12)

- Tips are minted tokens under the tip board's own policy, not entries of a registry.
- The tip board carries no trust; any identifier may be a target; the content is opaque, a KERI OOBI
  being one use of it.
- The asset name is the full hash of the target.
- Posting donates a fee fixed at deployment to the treasury, per tip asset minted, at least that
  amount; a burn needs no fee.
- A tip lives in its holder's wallet with no holding script; editing, handing over and burning are
  the holder's acts; there is no deposit.
- A reader takes one tip per output that carries an inline datum and ignores outputs without one.
