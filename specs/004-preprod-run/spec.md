# The tip board on preprod

Part of issue 1, its last item. Builds on the tip board model (`specs/001-tip-board`), the minting policy
(`specs/002-tip-asset-policy`) and the command-line tool (`specs/003-command-line`).

## What a user gets

Evidence that the tip board works on a public test network: tips about a real KERI identifier posted, edited, handed
over and burned on preprod with their measured costs, and a hunter that, given only the identifier, finds an OOBI for
it from the board alone.

## Decisions (2026-12-13)

- Two new preprod wallets for this run, Singular vaults created for it. Only their addresses are published; no key
  or passphrase enters a repository, a log or a report.
- Both wallets are funded from the preprod faucet, or, when the faucet cannot be used unattended, by a transfer from
  an existing preprod wallet whose signing key is used only by its file path. The second needs only enough to pay for
  its own actions (an edit, a hand-over or a burn takes its fee and collateral from an ada-only output of the
  holder).
- The fee is 1 ADA per tip (1,000,000 lovelace); the policy id for that fee is recorded.
- The identifier is the GLEIF Root (`EDP1vHcw_wc4M__Fj53-cJaBnZZASd-aMTaSyWEQ-PC2`). A tip's content is an OOBI record
  for it (target, URL, date) whose URL serves the identifier's key event log.
- The hunter is a script of this repository. Given only an identifier, it runs `tip-board read`, fetches each tip's
  URL, and accepts the first URL whose response is a key event log of that identifier (its inception event's
  identifier is the one asked for). It prints the accepted URL, or fails naming why each tip was rejected.
- The run uses a released `tip-board`. Until a release exists, everything that needs no release is done: the wallet,
  its funding, the hunter, and a dry run.

## The dry run (before the release)

- The post of the run is built on preprod with the main build and the funded wallet, and checked against the chain
  with `singular bundle-check`, which reports its fee and execution units; it is not submitted.
- The full sequence of steps runs on the development chain with the same build: two posts (one to the second wallet),
  an edit, a hand-over and a burn, with `read` and `changes` after each.
- The hunter runs on that development chain board, whose tips name the identifier's real public OOBI URL, and accepts
  it; it also rejects a tip whose URL serves another identifier's log.

## The run (after the release)

1. Post two tips about the identifier, one held by the first wallet and one by the second.
2. Edit one, hand one over (the second wallet signs), burn one.
3. After each step, `tip-board read` and `tip-board changes` are recorded.
4. Every transaction id with its fee, execution units and donation is recorded in the run report.
5. The hunter is run against preprod with only the identifier, and its output is recorded.

## Stories

| Story | Then |
|---|---|
| The hunter finds the OOBI of an identifier from the board | it prints the URL of the tip whose fetched log is the identifier's |
| A tip whose URL serves another identifier's log is not accepted | the hunter rejects it by name and accepts the right one, or fails when none is right |
| A board with no tips about the identifier | the hunter fails, saying no tip names the identifier |
| An OOBI URL that cannot be fetched | the hunter rejects that tip by name and goes on |

## Not established

- Reads are unproved: the board is read through the provider without a proof until the Lockness asset index is
  delivered. The hunter trusts the provider's answer about which tips exist; it trusts the fetched log only for the
  identifier it names, and does not verify the log's signatures.
