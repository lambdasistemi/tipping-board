# Design

## Who this is for

You are deciding whether to build on the tip board, or you are reviewing why it is what it is. This
page gives the shape of the design and, for each choice, what was chosen over what.

## How the steps work

```mermaid
sequenceDiagram
  participant W as Holder's wallet
  participant P as Tip board policy
  participant L as Ledger
  participant T as Treasury
  W->>P: post: mint one tip asset per tip
  P->>P: donation at least fee times tip assets?
  P-->>T: the transaction's donation goes to the treasury
  P-->>W: the tip asset lands in the output the transaction names
  W->>L: edit: spend the output, recreate it with new content
  L->>L: the holder's authorization is required to spend
  W->>L: hand over: send the output to another wallet
  W->>P: burn: burn the tip asset
  P-->>W: nothing is refunded, the holder keeps the output's value
```

The policy runs only when tip assets are minted or burned, so a burn transaction carries the policy's
witness and the policy accepts it with no donation; [The minting policy](policy.md) gives exactly what it
accepts. Editing and handing over are ordinary wallet transactions: no script of the tip board runs, and the ledger's rule that spending an output
needs its owner is what makes them the holder's acts.

## Discovery

You are building a reader and want to know how it finds the tips about an identifier. The tip board
puts nothing on chain for that: tips stay in the holders' wallets, and there is no shared address
and no board root.

The tips about an identifier are every unspent output that holds the asset made of the tip board's
policy and the hash of that identifier. A reader asks a ledger provider that commits the set of
unspent outputs indexed by asset. The provider answers with inclusion proofs for the outputs it
returns, with completeness proofs once it specifies them, and with incremental updates, which are
the difference between two block roots over that asset's range.

```mermaid
flowchart LR
  reader["whoever reads tips"] -- "unspent outputs holding the tip asset for the hash of X" --> index["ledger index by asset (not yet delivered)"]
  index -- "the outputs, with proofs" --> reader
  index -- "commits the unspent output set" --> ledger["the ledger"]
```

**Not yet delivered.** The ledger index by asset is Lockness work and does not exist yet; asset
indexes are a listed gap there. Until it does, readers cannot rely on proofs from it, and this
design does not say how they find tips in the meantime.

How a reader parses a tip's content, ranks tips and acts on them stays outside the design.

## Decisions

| Decision | Chosen | Rejected, and why |
|---|---|---|
| Where tips live | In the holder's own wallet, as the datum of the output holding the tip asset | A shared script address: it would make writers contend for a shared output and run a script on every edit |
| What a tip is identified by | Its own output, under an asset named by the target's full hash | One tip per target, or a registry: a registry's uniqueness and ordering buy nothing when each tip is an unverified claim; several tips about one target are harmless |
| What the chain checks | The fee at posting, and the holder's authorization for edit, hand-over and burn | Checking the content, its URL, its date or that it names the identifier: the reader checks what it fetches and ignores bad tips, so the chain would only add cost |
| How posting is priced | A fee per tip asset, donated to the treasury as the transaction's donation, fixed at deployment | A deposit with a refund: it would need accounting, a holding script and a split on burn |
| What a burn costs | Nothing, and it returns nothing | A burn fee or a refund: the holder already keeps the output's value, and a refund needs a script that holds it |
| Who controls a tip | Whoever holds the tip asset | A writer key in the datum: it would add a signature to check and a way for a tip to be stuck with a lost key; handing a tip over is harmless because a tip claims nothing about who posted it |
| Whether the tip board knows what an identifier is | No: the content is opaque | Reading checkpoints or key event logs: the tip board is useful to anything that wants to leave a note about anything, and a KERI OOBI is one use |
| How tips are discovered | Nothing on chain: a ledger index by asset answers "every unspent output holding this tip asset" | A shared address or a board root: it would put a script and a contended output on every post and edit, to answer a question the ledger can answer from the asset |

## The fee, exactly

The fee is due for each tip asset a post mints, and the donation must be at least that amount:
overpaying is accepted. A burn needs no fee. Three tips donating two fees are refused as a whole.
