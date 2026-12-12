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

The policy runs only when tip assets are minted or burned. Editing and handing over are ordinary
wallet transactions: no script of the tip board runs, and the ledger's rule that spending an output
needs its owner is what makes them the holder's acts.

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

## Open questions

Whether the fee is charged per tip asset or per transaction, and whether a donation above it is
accepted or must equal it, is still being decided. The model applies the fee per tip asset and
accepts any donation at or above it.
