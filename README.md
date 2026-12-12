# tipping-board

Anonymous tips about identifiers, posted on Cardano for a fee and held in wallets.

A tip is information about an identifier, keyed by the hash of that identifier. Posting costs a fee
donated to the treasury; the tip lives in its holder's own wallet; the holder edits, hands over and
burns it; nothing is refunded. The board judges nothing about a tip's content. One use is a KERI
OOBI: where an identifier's key event log is served. Discovery needs nothing on chain from the tip
board: the tips about an identifier are the unspent outputs holding its tip asset, served by a ledger
index by asset that is not yet delivered. Parsing, ranking and acting on tips are outside the design.
Discovery is described in the Discovery
section of the design page: https://lambdasistemi.github.io/tipping-board/design/#discovery

The tip board is stated in Lean first (`lean/`), and a simulator page is built from that model
(`simulator/`). The minting policy and a command line come after the model has been played and
accepted. Documentation, with the stories, the design and the simulator page: https://lambdasistemi.github.io/tipping-board/

## Verify

```sh
nix develop -c bash scripts/check-lean.sh        # the Lean builds with no sorry, standard axioms only
nix develop -c bash scripts/check-simulator.sh   # corpus, page, gates, mutant ledger
nix develop .#docs -c mkdocs build --strict      # the documentation
```
