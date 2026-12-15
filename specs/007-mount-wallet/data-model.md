# Data

- `Command`: the board's commands without `Submit`, plus `Wallet WalletCommand`. The provider field
  of each board command is the wallet library's `ProviderSettings` (URL, token file, network time
  directory, magic).
- The bundle is the wallet library's `Bundle`: command, network magic, signers, transactions with
  identity, envelope, deadline and effects. A board write fills it as it filled Singular's.
- The identity: board release and commit, wallet library release and commit.
