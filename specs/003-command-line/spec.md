# The tip board command-line tool

Part of issue 1. Builds on the tip board model (`specs/001-tip-board`, `lean/TipBoard`) and the minting policy
(`specs/002-tip-asset-policy`, `onchain/`).

## What a user gets

`tip-board`, a command-line tool to post, edit, hand over and burn tips and to read every tip about an identifier.
A writer never gives the tool a key: each write produces an unsigned bundle that the writer's wallet signs offline,
and the signed bundle is submitted. Anyone reads tips with no wallet at all.

## Decisions (2026-12-12)

- One wallet, one ledger-provider interface and external signing, as the other chain tools of this project:
  Singular's `singular-ledger-provider` interface (reads through `OutputQuery`), its Koios backend
  (`koios-ledger-provider`) chosen only when the provider is constructed, and Singular's bundle format, signed with
  `singular wallet sign` and submitted with `singular submit` (or the tool's own `submit`, which must accept the same
  files).
- The tip asset name of an identifier is the blake2b-256 hash of the identifier's UTF-8 bytes (32 bytes).
- The tool refuses a negative fee; the policy is the committed blueprint applied to the fee.
- What counts as one tip (A-012, A-013): one per unspent output holding the tip asset that carries an inline datum,
  whatever its unit count; outputs holding the asset without an inline datum are ignored.
- Reads are unproved: the provider answers by asset without a proof until the Lockness asset index is delivered. The
  tool says so in its help and its docs.

## Commands

| Command | Does | Signs |
|---|---|---|
| `tip-board policy --fee N` | prints the policy id and script for fee N; refuses N < 0 | no |
| `tip-board post --fee N --about ID (--output ADDRESS=FILE)... --donation D --wallet-address A --bundle OUT` | mints one tip asset named hash(ID) per `--output`, each in its own output to ADDRESS with the content of FILE as inline datum (several outputs may share an address or a content), donating D; A funds and signs | bundle |
| `tip-board edit --fee N --tip TXIN --content FILE --bundle OUT` | spends the tip output and recreates it with the new content, same holder and asset; refused unless TXIN holds a unit of the policy applied to N and an inline datum | bundle |
| `tip-board hand-over --fee N --tip TXIN --to ADDRESS --bundle OUT` | spends the tip output and recreates it at ADDRESS, same content and asset; refused unless TXIN holds a unit of the policy applied to N and an inline datum | bundle |
| `tip-board burn --fee N --tip TXIN --bundle OUT` | spends the tip output and burns its unit with the policy applied to N, no donation; refused when that policy id is not the tip asset's | bundle |
| `tip-board read --fee N --about ID` | lists every tip about ID: output reference, holder address, content | no |
| `tip-board changes --fee N --about ID --since HEIGHT` | lists every tip about ID posted, edited, handed over or burned in a block strictly after HEIGHT, from the provider's history range for that asset, each with its block height and transaction. A transaction that spends at most one tip of the asset and creates at most one is named post, edit, hand-over or burn; any other is listed as reshaped, with the tips it spent and created (content and holder) and its net mint, never paired by position | no |
| `tip-board submit SIGNED` | submits a signed bundle | no |

Signing: a bundle names, as its signer, the enterprise address of the payment key of the wallet that must sign (the
poster, or the tip's holder), whatever the holder address's staking part, so the holder's vault can sign it. A tip held
at a script address cannot be edited, handed over or burned by this tool, and the tool refuses it by name.

The bundled-output story compares the read with the board the Lean driver computes for a post of one output with the
holder, asset name and content the fixture was asked to build; the datum-less output contributes nothing.

The tool refuses to build a post whose donation is below the fee times its outputs, naming the policy's refusal ("the
treasury donation is below the fee for the tips posted"). The chain stays the authority: the journey also submits an
underpaid post built outside the tool, with fixed execution units so no local evaluation stops it, and the ledger
must refuse it.

Every expected board of the journey is computed by the Lean driver, never chosen by its shape: from the simulator's
corpus for the simulator's stories, and from the journey's own scenario files (kept apart from the simulator's) for
traces the simulator does not have, such as the history story's extended trace.

## Stories (the model's names)

| Story | Then |
|---|---|
| A controller posts a tip about its own identifier | `read` shows one tip, held by the poster |
| A post whose donation is below the fee is refused | the tool refuses to build it; an underpaid transaction built outside the tool is refused by the ledger; `read` shows nothing new |
| The holder edits its tip | `read` shows the new content, same holder |
| An edit by anyone but the holder is refused | the bundle cannot be signed by another wallet's vault (it is not among the signers) |
| The holder hands its tip over | `read` shows the new holder; the new holder can edit it |
| The holder burns its tip | `read` shows nothing; no donation was needed |
| Two tips about one target | `read` shows both; editing one leaves the other |
| Changes since a block height | `changes --about ID --since H`, with H the height of one journey step, lists exactly the later steps on that target, each as post, edit, hand-over or burn; the journey played for it ends by burning the target's last tip |
| A bundled output and a datum-less output | `read` counts the bundled output as one tip and ignores the datum-less one |

## Invariants

- **The tool builds what the model accepts:** on a development chain, every story above ends with `read`, mapped to
  the model's board (holder, asset name, content), equal to the board the Lean driver computes for that story.
- **Refusals come from the chain:** the underpaid post and the non-holder edit are refused by the ledger or the
  signer, never only by the tool.
- **Changes are complete over the journey:** on the development chain, `changes --about ID --since H` names every
  step on that target after H and no other.
- **Counting:** the read's count follows the rule above for every output shape.
- **No key in the tool:** no command takes a signing key or a passphrase.

## Out of scope

Preprod runs (the next item of issue 1), the hunter, proofs of the read. Changes across all targets at once: the
provider's history is read per asset, and a target whose only tip was burned has no live output to find its name by;
listing them needs a history read by policy, which the provider interface does not have.
