# The command line

## Who this is for

You want to post, edit, hand over or burn a tip from a terminal, or read the tips about an identifier
without a wallet. `tip-board` builds each write as an unsigned bundle and none of its own commands takes a key. Your wallet
signs the bundle offline with `tip-board wallet`, and the signed bundle is submitted with it; those wallet commands
do take a key, a vault and a passphrase, as [the wallet commands](wallet.md) say.

- **Post** one or more tips about an identifier, each to the address you name, paying the tip board's fee.
- **Edit** the content of a tip you hold, or **hand it over** to another address.
- **Burn** a tip you hold.
- **Read** the tips about an identifier, with no wallet at all.
- **Ask for changes**: what happened to the tips about an identifier after a block height.

```mermaid
sequenceDiagram
  participant U as You
  participant T as tip-board
  participant P as The provider
  participant W as Your wallet (offline)
  U->>T: post, edit, hand-over or burn
  T->>P: reads the outputs it needs
  T-->>U: an unsigned bundle file
  U->>W: tip-board wallet sign the bundle
  W-->>U: witness files
  U->>T: tip-board wallet submit the bundle with the witnesses
  T->>P: sends the signed transaction
  U->>T: read the tips about the identifier
  T->>P: the unspent outputs holding the tip asset
  P-->>T: the outputs
  T-->>U: one line per tip
```

## Install

`nix build github:lambdasistemi/tipping-board#tip-board` builds the tool, and
`nix run github:lambdasistemi/tipping-board#tip-board -- --help` runs it without installing it. From a checkout,
`nix run .#tip-board -- --help` does the same. The wallet side is in the same program: `tip-board wallet --help`
lists the commands that make a vault, show its address, sign a bundle, submit it and pay ada. Nothing else needs to be installed.

## What you need

- The provider: a Koios-shaped service and the network it serves, given to every command that reads or sends as
  `--koios-url URL --network-magic N`. A token file (`--koios-token-file`) and the pinned network time files
  (`--network-time`) are optional. These are the wallet's shared settings: the flag, the variable (`CWT_KOIOS_URL`,
  `CWT_NETWORK_MAGIC`, `CWT_KOIOS_TOKEN_FILE`, `CWT_NETWORK_TIME`) or the key of the wallet configuration file
  (`--wallet-config`, or `CWT_CONFIG_FILE`) give them to `tip-board post`, `read`, `changes`, `edit`, `hand-over`,
  `burn` and to every `tip-board wallet` command alike.
- A wallet that signs bundles offline: `tip-board wallet sign` signs the bundle `tip-board` writes, and
  `tip-board wallet submit` sends it. [The wallet commands](wallet.md) are the library's own, mounted unchanged, and they
  are the commands that take a signing key, a vault and a passphrase. None of the board's own commands (`policy`,
  `post`, `edit`, `hand-over`, `burn`, `read`, `changes`) takes a key, a key file or a passphrase.
- The fee of the tip board you use: the policy is the committed blueprint applied to that fee, so a different
  fee is a different tip board.

## The commands

| Command | What it does |
|---|---|
| `tip-board policy --fee N` | prints the policy id and the applied script, one per line (`policy-id HEX`, `script HEX`), for the fee N; refuses a negative fee |
| `tip-board post --fee N --about ID --output ADDRESS=FILE ... --donation D --wallet-address A --bundle OUT` | mints one tip per `--output`, each to its address with the content of its file, donating D; the wallet at A funds the post and signs |
| `tip-board edit --fee N --tip TXID#INDEX --content FILE --bundle OUT` | recreates the tip with the new content, for the same holder; refused unless the output holds a unit of the policy for N and an inline datum |
| `tip-board hand-over --fee N --tip TXID#INDEX --to ADDRESS --bundle OUT` | recreates the tip at ADDRESS with the same content; refused on the same terms |
| `tip-board burn --fee N --tip TXID#INDEX --bundle OUT` | burns the tip's unit; no donation; refused when the policy for N is not the tip's |
| `tip-board read --fee N --about ID` | lists the tips about ID, one row of three tab-separated fields per tip: output reference, holder address, content |
| `tip-board changes --fee N --about ID --since HEIGHT` | lists what happened to the tips about ID in blocks strictly after HEIGHT, one row of five tab-separated fields: block height, transaction, post, edit, hand-over, burn or other, holder address, content. A transaction is named post, edit, hand-over or burn only when it spends at most one tip of the asset and creates at most one, and the mint agrees; any other is `other`, and its row gives the net mint and, as JSON, every tip it spent and created, never paired by position |
| `tip-board wallet ...` | the wallet commands: make a vault, show its address, check, sign and submit a bundle, pay ada; see [the wallet commands](wallet.md) |

The identifier is hashed with blake2b-256 to give the tip asset's name, so the same identifier always finds the
same tips. A tip is the content as an inline datum on an output that holds the tip asset.

## How a row shows the content

A row is always one line. The content starts with its kind: `text:` for bytes that are UTF-8 text, with a backslash,
a tab, a line break, a carriage return and any other control character written as `\\`, `\t`, `\n`, `\r` and
`\uXXXX`; `hex:` for bytes that are not text, in hex; `datum:` for an inline datum that is not bytes.

## What the tool refuses

- A post whose donation is below the fee times its outputs: the tool says "the treasury donation is below the
  fee for the tips posted" and builds nothing.
- An edit, hand-over or burn of an output that is not live, whose holder is a script address, or that is not a tip: an output that holds no unit of the policy for the given fee (an asset of another policy among them) or carries no inline datum is refused as no tip.
- A burn whose fee gives a policy other than the tip asset's.
- A height for `--since` that no block can follow.
- An edit, hand-over or burn signed by a wallet that does not hold the tip: `tip-board wallet sign` refuses it
  because the wallet's address is not among the bundle's signers, and writes nothing. The bundle names the enterprise
  address of the holder's payment key as its signer, so a holder at a base address signs with the same vault.

Beyond the tool, the ledger is the authority: a post that donates too little and is built outside the tool is
refused when it is submitted.

## What a read counts

One tip is one unspent output that holds the tip asset and carries an inline datum, whatever its number of
units. An output that holds the asset with no datum, or with only a datum hash, is not a tip and is ignored. An
output that bundles several units counts once.

## What is not proved

The provider answers a read by asset, without a proof that the list is complete or that it is the chain's
answer. Until a proved index by asset is delivered, treat a read as a claim by the provider, and check what a
tip points to as [the design](design.md) says. A change list is read from the provider's history of the asset
in the same way.

## How it is held to the model

On a development chain the journey plays every story and fork of [the stories page](stories.md) that one command
per step can express: 27 stories and forks, and the journey's own two scenarios. Not played are the stories whose first step posts about several
identifiers at once (three tips in one transaction, and three tips donating two fees, with their forks) and the fork
of a post with nothing to post, which the command line refuses before it runs. Each step is built by the tool, its
bundle checked by `tip-board wallet bundle check` and by Singular's provider inspection, signed by a wallet's vault
with `tip-board wallet sign` and submitted with `tip-board wallet submit`; the journey also pays with `tip-board wallet send`
and reads the payment back from the chain, and reads with the provider given by variables and by the configuration file; after each step `tip-board read` is mapped to the model's board and compared with the board the Lean driver
computes for that step, from the simulator's corpus for its stories and from the journey's own scenario files for the
traces it adds: the history of one identifier through a hand-over and a burn, and a content that spans lines.

Two checks use a transaction the tool never builds: one bundle that puts two tip units in one output with a datum and
one unit in another with none, and a post that donates less than the fee, which the ledger refuses by failing the
policy: `tip-board wallet submit` sends it and ends with status 15, the outcome unknown, because the development chain's answer
is not a verdict the wallet reads as a ledger refusal (status 11), and the development chain's own record of its exchanges
shows the node refusing that transaction with the policy's failure. The unit tests cover the hashing, the compiled policy against the compiler's own application of the blueprint,
the counting over every output shape, what an edit accepts, the refusals, the range asked of the history, the
classification of each change from the transaction itself, the row format, the bundle and the absence of any key
option, and mutants of each of these fail a test. `nix run .#offchain-check` runs the unit tests and the mutants, and
`nix run .#journey-check` the journey; each is a job of the repository's continuous integration.

The help of every board command is a snapshot checked in under `offchain/test/help/`, and the page of the wallet commands,
[wallet.md](wallet.md), is the library's own page rendered for `tip-board wallet`; the unit tests fail when either goes
stale. To render the page again, from the repository root run
`nix develop .#offchain -c bash scripts/render-wallet-page.sh docs/wallet.md`; the page is written to a temporary file
first, so a failure leaves the committed page as it was.

## Find an OOBI for an identifier: the hunter

You have an identifier and nothing else, and you want a URL that serves its key event log. `scripts/hunter.mjs` reads
the tips about the identifier, fetches each tip's URL, and prints the first URL whose response is a key event log of
that identifier.

```mermaid
flowchart LR
  id["an identifier"] -- "tip-board read" --> tips["the tips about it"]
  tips -- "each tip's content is an OOBI record with a URL" --> fetch["fetch the URL"]
  fetch -- "the inception event of the log names the identifier" --> accepted["print the URL"]
  fetch -- "another identifier, an unreachable URL, or no log" --> rejected["reject the tip by name, go on"]
```

`node scripts/hunter.mjs --about ID --fee N --koios-url URL --network-magic N [--tip-board PATH]` prints the accepted URL
and exits 0. Every rejected tip is named on the error output with its output reference, its URL and the reason. When no
tip is accepted it exits 1 and says either that no tip names the identifier or that no tip led to a key event log of it.

The hunter decides by the identifier of the log's first event, and takes a response for the log only when the response
itself begins with that event: a web page that quotes an inception event is rejected. It does not verify the log's signatures, and it trusts the
provider's answer about which tips exist, which is [not proved](#what-is-not-proved). The journey plays its four stories
on a development chain, with the logs served locally: a tip whose log is the identifier's is accepted, a tip whose URL
serves another identifier's log is rejected by name, a board with no tip about the identifier fails, and an unreachable
URL is rejected by name while the next tip is tried.
