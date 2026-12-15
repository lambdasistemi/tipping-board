# Plan

## Strategy

One behaviour slice, because removing `tip-board submit` and moving the journey to
`tip-board wallet` must land in one commit to stay bisect-safe.

- Pin `lambdasistemi/cardano-wallet-tools` as a source package at main `e832003`; before
  ready-to-merge, move the pin to the `v0.2.0` tag. The same ledger line as the board, so one plan.
- The command line is `opt-env-conf`: the board's commands are the program's own; `wallet` mounts
  `walletParser` with the board's mount (invocation `tip-board wallet`). Board commands read the
  provider through `withWalletSettings mount providerSettingsParser`.
- Writes keep their arguments; the bundle they write is the wallet library's bundle.
- Reads and builds keep Singular's registry library, opened from the shared provider settings.
- The packaged executable stamps the board's commit and the wallet library's commit.
- The journey and the run script use `tip-board wallet create/address/sign/bundle-check/submit`
  and add a `tip-board wallet send` leg; the development chain stays Singular's devnet facade.
- Docs: generated wallet page, `command-line.md` and runbooks updated.

## Live boundaries

Koios-shaped provider of the development chain (Singular's devnet facade) for reads, submit and
send.

## Checks (hosted)

Build Gate, Command line (`nix run --quiet .#offchain-check`), Development chain journey
(`nix run --quiet .#journey-check`), Docs build (presentation gate and `mkdocs build --strict`).

## Budget

Candidate gate: 20 minutes (offchain-check about 3, journey about 8 locally after the first build).
