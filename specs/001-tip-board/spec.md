# The tip board: anonymous tips about identifiers, on Cardano (#1)

The tip board is stated in Lean first, and the simulator page is built from that model. The minting
policy, the command line, test vectors and a test network deployment come after the model has been
played and accepted.

## The design

- **The tip board carries no trust.** A tip is information about an identifier, keyed by the hash of
  that identifier. Its content is opaque to the tip board. One use: a KERI OOBI, a URL where an
  identifier's key event log is served, with a date. Whoever reads tips fetches what they point to,
  verifies it themselves (KERI events and receipts are self-verifying) and ignores tips that do not
  check out. How a reader parses a tip's content, ranks tips and acts on them is the reader's
  business, outside this design; what counts as one tip is part of it (below).
- **A tip asset is minted under the tip board's own policy.** Its name is the full hash of the target
  identifier, with no suffix. Several tips about one target are several units of one asset, in
  different outputs.
- **Posting costs a fee.** The policy mints tip assets only when the transaction donates to the
  treasury (`treasury_donation`, Aiken stdlib `cardano/transaction.ak:77`) at least the fee for each
  tip asset it mints. The fee is fixed when the tip board is deployed. Overpaying is allowed. There
  is no deposit and no refund.
- **A tip lives in its holder's own wallet**, as the inline datum of the output holding the tip
  asset. There is no holding script and no shared address.
- **Editing** is an ordinary wallet transaction that recreates the output with a new datum; no
  script runs.
- **Removing:** the policy lets whoever holds a tip asset burn it; a burn needs no fee. Nothing is
  split; the holder keeps the output's minimum ADA, as with any output.
- **Whoever holds the asset controls the tip.** Sending it to another wallet hands it over, which is
  harmless: the tip claims nothing about who posted it.
- **The chain checks nothing in the datum**, nor that the content names the identifier whose hash is
  the asset name.
- **Any identifier may be the subject of a tip**, a KERI witness's included.
- **Discovery needs nothing on chain from the tip board** (decided 2026-12-12). Tips stay in the
  holders' wallets; there is no shared address and no board root. The tips about X are every unspent
  output holding the asset (tip board policy, hash of X). A ledger provider that commits the UTxO set
  indexed by asset answers that query with inclusion proofs, with completeness proofs once that
  provider specifies them, and with incremental updates as the difference between two block roots
  over the asset's range. Readers rely on that provider; it is Lockness work, not yet delivered
  (asset indexes are a listed Lockness gap).

Precision taken from the ledger and the design, not added to them:

- A minting policy sees only its own transaction. It cannot see whether a tip about the same target
  already exists, so any number of tips per target can live at once.
- Spending an output needs its owner's authorization; that is the ledger's rule, not the policy's.
  It is what makes editing, handing over and burning a holder's acts.
- The policy runs only when tip assets are minted or burned. It cannot make a tip asset stay alone in
  its output or keep an inline datum: a holder's wallet may bundle several units in one output or
  drop the datum. The model covers tips as posted, one unit in one output with its content; other
  output shapes are outside its guarantees. A reader takes one tip per output that carries an inline
  datum, whatever its unit count, and ignores outputs without one. What the chain guarantees is that
  every unit was paid for.

## Requirements

| id | requirement |
|---|---|
| R1 | Posting is accepted only when the transaction's treasury donation is at least the fee for each tip asset it mints. Several tips may be posted in one step. The asset name, where the asset goes and the content are not judged. |
| R2 | Editing, handing over and burning a tip are accepted only when its holder authorizes the transaction. Editing may set any content; handing over may name any wallet; burning removes the tip and returns nothing beyond the output's own value. |
| R3 | A step never changes a tip it does not name. |
| R4 | Every refusal has a name. |
| R5 | The fee is a parameter fixed at deployment, and every requirement holds for every fee. |

## Invariants

| name | fails when | holds when |
|---|---|---|
| posting pays the fee | a post is accepted whose treasury donation is below the fee times the number of tip assets minted | the post is refused |
| every tip asset paid for | the live tip asset units exceed the units posted with their fees, or a burn removes a tip without burning its asset | each posted tip mints one unit and pays one fee; each burn removes one tip and one unit |
| tip content not judged | the outcome of a post or an edit depends on the content, or on whether it names the identifier whose hash is the asset name | only the fee, the donation and the holder's authorization decide |
| many tips per target | a post is refused because a tip asset with the same name exists | it is accepted as its own output |
| only the holder edits, hands over or burns | an edit, hand-over or burn without the holder's authorization is accepted | it is refused |
| a hand-over moves control | after a hand-over the old holder can still edit or burn the tip, or the new one cannot | control follows the asset |
| burning returns no fee | a burn pays anything beyond the output's own value back, or needs a donation | the holder keeps the output's value; nothing else moves |
| other tips untouched | a step changes a tip it does not name | other tips are identical |

## Stories to play

1. A controller posts a tip about its own identifier with its agent OOBI, paying the fee.
2. A third party posts a tip about another identifier with a witness OOBI.
3. A writer posts three tips in one transaction, donating three fees.
4. A post whose donation is below the fee is refused.
5. A post of three tips donating two fees is refused.
6. The holder edits its tip's content.
7. An edit by anyone but the holder is refused.
8. A tip whose content is not an OOBI at all (a malformed date, an unknown scheme, a target that does
   not match its asset name, or free text) is accepted.
9. The holder hands its tip to another wallet; the new holder edits it and the old one cannot.
10. The holder burns its tip; it keeps the output's value and gets no fee back.
11. A burn by anyone but the holder is refused.
12. Two tips about one target, from two holders, live side by side as two units of one asset;
    editing one leaves the other.
13. A KERI witness is listed with an ordinary tip about the witness's identifier.
