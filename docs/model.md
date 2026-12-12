# The model

## Who this is for

You want to know exactly what is guaranteed. The tip board is stated in Lean first. The Lean model
under `lean/` governs what every later layer (the [minting policy](policy.md), a command line, these docs) may
do, and the simulator on this site is built from it.

```mermaid
flowchart TB
  model["Lean model: the step function and its theorems"] --> driver["driver: runs every story and a grid of steps"]
  driver --> corpus["corpus: every verdict, accepted and refused"]
  corpus --> core["simulator core: the step function transcribed"]
  corpus --> page["page: the stories, free play, the guarantees"]
  core --> gates["gates: replay every verdict, catch fabricated violations"]
  model --> mutants["mutant ledger: one edit per guard, each killed by a theorem"]
```

## What the model covers

- The state: a finite collection of tips, each with its identity, holder, asset name and content.
- The steps post, edit, hand over and burn, with a named refusal for every failed check.
- The asset name and the content as opaque values that the board stores and never judges.
- The fee, any natural number of lovelace, fixed at deployment, and the treasury donation a post must carry.
- The holder's authorization as a given: the model records that the ledger's spending check passed and never restates signatures.

## What is guaranteed

| Guarantee | Meaning |
|---|---|
| Posting pays the fee | A post is accepted only when the donation covers the fee for every tip asset it mints |
| Every tip asset is paid for | Each posted tip mints one unit and pays one fee; each burn removes one tip and one unit |
| Tip content is not judged | The outcome of a post, an edit or a hand-over does not depend on the content, the asset name or the holder a post names |
| Many tips per target | A post is never refused because a tip asset with the same name exists |
| Only the holder acts | An edit, a hand-over or a burn without the holder's authorization is refused |
| A hand-over moves control | After a hand-over the new holder acts and the old one cannot |
| Burning returns no fee | A burn needs no donation, returns nothing and does not read the donation |
| Other tips are untouched | A step changes the tips it names and no others |

## What the model does not cover

- Bytes: CBOR datums, asset-name encoding, the hash function, signatures.
- Minimum ADA and transaction fees.
- Wallet outputs that bundle several tip asset units or hold one without a datum: the policy cannot prevent them.
- What the content means, what a URL serves, and how a reader parses, ranks and acts on tips. How tips are discovered is in the [Discovery](design.md#discovery) section of the design. What counts as one tip, one per output that carries an inline datum, is part of the design; outputs that bundle several units or hold one without a datum are outside the model.
