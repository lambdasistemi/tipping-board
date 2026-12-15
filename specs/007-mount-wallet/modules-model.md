# Modules

| module | responsibility | depends on |
|---|---|---|
| `app/Main` | runs the program's parser and dispatches: board commands to `TipBoard.Command`, `wallet` to the library's runner with the library's chain backend | `TipBoard.Options`, `TipBoard.Command`, cardano-wallet-tools:wallet |
| `TipBoard.Options` | the board's own commands as `opt-env-conf` settings, the mount, the program's identity; provider settings come from the shared wallet settings | cardano-wallet-tools:wallet |
| `TipBoard.Command` | runs a board command; opens Singular's registry reads from the shared provider settings; no submission | Singular registry library |
| `TipBoard.Bundle` | writes the wallet library's bundle for a built transaction | cardano-wallet-tools:ledger |

Removed: the board's own provider parser and the `Submit` command. Singular's command-line library
(`registry-cli`) leaves the build if nothing else needs it.
