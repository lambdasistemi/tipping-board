# The tip board: what the Lean left open

One seat wrote the Lean model, the statements and the simulator. The measurement this record
normally makes, what a simulator built from the Lean alone has to guess, is therefore void here:
nothing below shows what the Lean carries to a reader who never saw the design. What the record
still holds is every decision the Lean did not make for the simulator, every place where a sentence
of the specification and a definition could part, and every value the model leaves free.

## Where each thing comes from

| What the page uses | Source |
| --- | --- |
| The step functions and the refusal names | transcribed from `lean/TipBoard/Model.lean` |
| The fee of the stories | not in the model's behaviour: one million lovelace, a parameter the page lets the reader set, any natural number |
| The asset names | not in the model (the hash is opaque); the driver and the stories use `hash-of-` followed by the identifier, a stand-in for the full hash of the identifier |
| The wallets | stand-in texts shaped like payment key hashes (the first 56 hexadecimal characters of a hash of a label); no claim that any real identifier is held by such a wallet |
| Identifiers and OOBIs | real ones from the GLEIF Root, its delegator, the Cardano Foundation issuer and wallet, and a preprod witness; the page shows them as given |
| The content of an OOBI tip | one text holding a target, a URL and a date as a JSON object; the board never reads it |
| The plain-language reasons of each refusal, the stories' prose, the donation line | page text, checked against the refusal names of the Lean, never against a Lean string |

## Decisions the specification made and the model carries

- **The content and the asset name are opaque.** The model stores them and never judges them; a post is decided by the fee and the donation, an edit, hand-over or burn by the holder's authorization.
- **The holder's authorization is evidence.** The model takes the ledger's spending rule as a flag per wallet and never restates signatures.
- **A hand-over keeps the content and an edit keeps the holder.**
- **A burn observes a donation it never reads**, so that "a burn needs no donation" is a statement about the step.
- **Tips are modelled as posted**: one unit of the tip asset in one output with its content, which is what counts as one tip: one per output that carries an inline datum. Outputs that bundle several units or hold one without a datum are outside the model, because the policy runs only when tip assets are minted or burned.
- **The fee is per tip asset and a donation above it is accepted.** Whether it is per tip asset or per transaction, and at least or exactly, is an open question; the model applies per tip asset, at least.

## Decisions the Lean did not make, and what was done

1. **Tip identity.** A tip is addressed by its own identity, allocated from a counter on the board, kept through an edit and a hand-over and never given again after a burn. On chain an edit spends the output and recreates it under another output reference; the model keeps the tip's identity across it and does not state the new reference.
2. **Several tips in one post** are charged together: the donation must cover the fee for every tip asset, and the step is all or nothing. A post of no tip is refused.
3. **Evidence belongs to one transaction.** The stories and the page give each step its own authorizations; an authorization of an earlier step does not carry over.
4. **Guard order.** A post checks that there is a tip, then the donation; an edit, a hand-over and a burn check that the tip exists, then the holder.
5. **The fee due is computed exactly.** The page and the core compute the fee times the number of tip assets with exact integers and refuse numbers the page cannot hold exactly.

## Where prose and definition could part

- The specification says a burn "returns nothing beyond the output's own value"; the model has no values for tips at all, so a tip carries no deposit and a burn removes the tip and nothing else.
- The specification says the holder "authorizes" the transaction; the model reads that as an evidence flag per wallet, and the page lets the reader choose who authorizes, including a typed wallet.
- The specification says nothing about the order in which several tips are posted; the model gives them consecutive identities in the order of the outputs.

## What the page checks about itself

Every theorem of `lean/TipBoard/Goals.lean` has one executable row. Twenty-three rows quantify over the steps of the corpus; two concern the refusal names. Each is exhibited by at least one story or grid step, holds on every cell of the Lean corpus and goes red on a fabricated violation. The rows and the model were written by one author; the oracles of the rows are a second statement of the same rule, not an independent derivation of it.
