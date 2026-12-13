# The tip board

## Who this is for, and what you can do

You know something about an identifier: where its key event log is served, who vouches for it, a
note worth leaving. The tip board lets you post that as a **tip** on Cardano. A tip is anonymous, it
costs a fee, it lives in your wallet, and nobody has to agree with it. Whoever reads tips checks
what each one points to and ignores the ones that do not check out.

- **Post** a tip about any identifier, paying a small fee to the treasury.
- **Edit** the tip's content later, or **hand it over** to another wallet.
- **Burn** the tip when it is no longer worth keeping. Nothing is refunded and nothing is owed.
- **Read** every tip about an identifier with one query, because the tip asset's name is the full
  hash of that identifier. The query is served by a ledger index by asset, which is not yet
  delivered; see [Discovery](design.md#discovery).

The first use is a KERI OOBI: a URL where an identifier's key event log is served, with a date. The
tip board does not know that. Its content is opaque, and the board never judges it.

```mermaid
flowchart LR
  poster["a wallet that posts"] -- "post: donates the fee to the treasury" --> policy["tip board policy"]
  policy -- "mints one tip asset per tip" --> wallet["the holder's wallet: an output with the tip asset and the content as its datum"]
  wallet -- "edit, hand over: ordinary wallet transactions" --> wallet
  wallet -- "burn: the transaction carries the policy's witness, which accepts it without a donation" --> policy
  reader["whoever reads tips"] -- "unspent outputs holding the tip asset for the hash of an identifier" --> index["ledger index by asset (not yet delivered)"]
  index -- "the unspent outputs holding that asset, in every holder's wallet" --> reader
  index -- "commits the unspent outputs" --> wallet
  reader -- "fetches what the content points to, checks it, ignores bad tips" --> world["the identifier's own data"]
```

## Where to go next

| You want to | Read |
|---|---|
| See what happens when you post, edit, hand over, burn, or get refused | [Stories](stories.md) |
| Know why it is shaped this way and what was rejected | [Design](design.md) |
| Know exactly what is guaranteed and what is not | [The model](model.md) |
| Know what the tip asset policy accepts and what it costs | [The minting policy](policy.md) |
| Post, edit, hand over, burn and read tips from a terminal | [The command line](command-line.md) |
| See it run on a public test network, and find an identifier's OOBI | [The preprod run](preprod-run.md) |
| Play it | [The simulator](simulator.md) |
