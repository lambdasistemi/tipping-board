# Plan: the tip board on preprod

## Model position

Below: the run exercises the merged tool on a public network and adds a hunter script over `tip-board read`; the Lean
model, the policy and the tool's commands do not change.

## Layers

1. **Hunter script** under `scripts/`, with its stories played on the development chain by the journey: a tip whose
   URL serves the identifier's key event log is accepted; a tip serving another identifier's log, an unreachable URL
   and an empty board are rejected by name. The logs are served locally in the journey; the live OOBI is fetched only
   in the dry run and the run.
2. **Run report** `docs/preprod-run.md`, linked from the home page: the wallet addresses, the funding transaction, the
   policy id for the fee, the dry run's `bundle-check` report and development chain record, and, after the release,
   every preprod transaction with its fee, execution units and donation, the `read`/`changes` outputs, and the
   hunter's output.

## Checks (CI)

- Existing, unchanged: `lean-check`, `simulator-check`, `policy-check`, `offchain-check`, docs build.
- `journey-check` plays the hunter's stories (CI change in this ticket).

## Checkpoints

1. Pre-push of the dry run: hunter, its journey stories, the run report's dry-run section.
2. After the release: the run and its report.
