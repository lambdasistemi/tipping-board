# Stories

## Who reads this page

You want to know what a person does with the tip board and what they see, including when the board
says no. Each story below is played step by step on the [simulator](simulator.md), from a corpus the
Lean model produces, and each is tied to the theorems that guarantee it.

```mermaid
stateDiagram-v2
  [*] --> Posted: post, paying the fee
  Posted --> Posted: edit by the holder, any content
  Posted --> Handed: hand over by the holder, to any wallet
  Handed --> Handed: edit by the new holder
  Posted --> Gone: burn by the holder, no fee, nothing returned
  Handed --> Gone: burn by the new holder
  Gone --> [*]
```

## The stories

| Story | What you do | What you see |
|---|---|---|
| A controller posts a tip about its own identifier | Post its agent OOBI, donating one fee | The tip is on the board, held by the controller's wallet |
| A third party posts a tip about another identifier | Post a witness OOBI about the GLEIF Root | Accepted: the board asks nothing about who you are or what you know |
| A writer posts three tips in one transaction | Donate three fees for three tips | All three are posted, each under its own identity |
| A post whose donation is below the fee | Donate one lovelace too little | Refused: nothing is posted unless every tip asset is paid for |
| Three tips donating two fees | Post three tips, donate two fees | Refused as a whole, not two of the three |
| The holder edits its tip | Replace the URL and date | The content changes; the asset and the holder stay |
| An edit by anyone but the holder | Another wallet tries to edit | Refused: the holder did not authorize |
| A tip whose content is not an OOBI | Post a malformed date, an unknown scheme, a mismatched asset name, or free text | Accepted: the board judges nothing about content; whoever reads tips ignores such tips |
| The holder hands its tip over | Send it to another wallet, then the old holder tries to edit | The old holder is refused: the holder did not authorize; the new holder edits it |
| The holder burns its tip | Burn, with no donation | The tip is gone; the holder keeps the output's own value; nothing is refunded |
| A burn by anyone but the holder | Another wallet tries to burn | Refused: the holder did not authorize |
| Two tips about one target | Two wallets post under one asset name | Two units of one asset live side by side; editing one leaves the other |
| A KERI witness is listed | On a board deployed with a fee of nothing, post a tip about the witness's identifier, donating nothing | Accepted as an ordinary tip: there is no special kind for a witness, and a board whose fee is nothing takes a post without a donation |

## What every refusal looks like

There are four refusals, and each has a name: nothing to post, the treasury donation is below the
fee for the tips posted, no such tip, and the holder did not authorize. Nothing else is ever
refused, which is the point: the board checks the fee and the holder and nothing about the tip.
