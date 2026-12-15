# Mount the shared wallet commands in the tip board

Issue: https://github.com/lambdasistemi/tipping-board/issues/7

## Stories

**A tip board user signs and submits with the tip board alone.** They create a vault, read its
address, sign the bundle `tip-board post` wrote, check it, submit it and pay ada from the vault,
all with `tip-board wallet …`, without installing `singular` or `cwt`. When it works they see the
same pages, flags, variables, exit statuses and receipts `cwt` gives; when a command is refused it
is refused as `cwt` refuses it, named as `tip-board wallet`.

**A user who typed `tip-board submit` is told it does not exist.** The command is refused as an
unknown command, with the usage line and a pointer to help; submitting is `tip-board wallet submit`.

**A user configures the chain once.** The Koios address, its token file, the network time
directory and the network magic are the wallet library's shared settings: the same flag, the same
`CWT_*` variable and the same key of the wallet configuration file reach `tip-board post`,
`read`, `changes`, `edit`, `hand-over`, `burn` and every `tip-board wallet` command. The board's
own settings (`--fee`, `--about`, `--bundle`, …) stay its own. The flags the board accepted before
(`--koios-url`, `--koios-token-file`, `--network-time`, `--network-magic`) keep their names, so no
command line in use changes; the board read no variable and no configuration file before, so
nothing is removed and nothing needs refusing.

**A user asks what they are running.** `tip-board --version` and the version row of `tip-board
--help` (where `opt-env-conf` states it, as for `cwt`) name the board's release and commit and the
wallet library's release and commit it embeds.

## Requirements and invariants

| invariant | holds when | fails when |
|---|---|---|
| wallet-tree-mounted-unchanged | for every command of the wallet tree, `tip-board wallet <command> --help` equals `cwt <command> --help` with `cwt` replaced by `tip-board wallet`, the `cwt` built from the same pin; the set of commands is read from the tree, not listed by hand | a command is missing, added, renamed or its page differs |
| top-level-submit-refused | `tip-board submit …` exits with the usage status, naming the unknown command | it runs, or exits 0 |
| version-names-both | the packaged `tip-board --version` prints the board's release and commit and the wallet library's release and commit, each compared exactly, and the overview's version row states the same; neither reads `unknown` on the packaged build | either is missing, inexact or `unknown` |
| board-reads-shared-settings | a board command given the provider only by `CWT_*` variables, or only by the wallet configuration file, reads the chain from that provider | it ignores them or requires its own flag |
| bundles-signed-by-the-mount | a bundle any board write produces is checked, signed and submitted by `tip-board wallet bundle-check`, `sign` and `submit` on the development chain | any of them refuses a bundle the model accepts |
| wallet-send-on-devnet | `tip-board wallet send` pays from a journey vault on the development chain and the payment is seen on chain | the send is refused or not observed |
| command-lines-preserved | every board command line in the journey, the run script and the docs gives the same outcome as before the change, refusals included | an outcome changes other than the removed `tip-board submit` |
| no-singular-signing-or-submission | signing and submission go only through the wallet library and haskell-lockness; the program no longer depends on Singular's command-line library (`submitBundleFor`, `koiosEnv`). The run script and the journey keep `singular bundle-check` for the provider inspection of a bundle (fee against the minimum, execution budgets), which the wallet library's offline `bundle-check` does not do (cardano-wallet-tools#33) | the dependency or a signing or submitting call through Singular remains |
| help-meets-the-bar | the board's overview fits a screen, every board command has its own `--help` with a description on every option, and the help pages are snapshots checked in CI | a page is missing, a description is missing, or a page changes without its snapshot |
| docs-quote-the-program | the wallet page is the library's generated page for `tip-board wallet`, checked for staleness in CI; `docs/command-line.md` and the runbooks name `tip-board wallet sign`/`submit` and no longer `singular wallet sign`, `singular submit` or `tip-board submit` | a stale page or an old invocation remains |

## Out of scope

The registry logic (reads, builds) stays on Singular's registry library. Its pin moves from v1.2.0
(e5562680) to 6193aa65, whose development-chain Koios facade returns the block keys the wallet
library's Koios backend reads (Singular #878); the library the board links differs from v1.2.0 only
by the contract table data file recording that release. The facade answers a node's rejection of a
submission with a bare string, so `tip-board wallet submit` reports it as sent with an unknown
outcome (singular#883); the journey confirms the node's refusal of an underpaid post from the
facade's record of the exchange. The policy, the Lean model and the simulator do not change.
