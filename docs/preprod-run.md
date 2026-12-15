# The tip board on preprod

## Who this is for

You want to know that the tip board works on a public test network, with real money rules and a real identifier, and
what each step costs. This page records the preparation: two funded wallets, the policy for the run's fee, the run's
first post built and checked against preprod without being sent, the whole sequence played on a development chain, and
the hunter that finds the identifier's OOBI from the board alone. The run itself was made on preprod with release 1.0.0 of the tip board and Singular 1.2.0, and its five transactions are listed below with what the chain recorded for each.

```mermaid
flowchart LR
  funding["a test wallet funds the two run wallets"] --> wallets["first wallet, second wallet"]
  wallets -- "tip-board builds, the vault signs" --> steps["post, post, edit, hand over, burn"]
  steps -- "tip-board read" --> board["the tips about the identifier"]
  board -- "hunter: fetch each URL, check the log's first event" --> url["the identifier's OOBI URL"]
```

## The identifier and its tip

The identifier is the GLEIF Root, `EDP1vHcw_wc4M__Fj53-cJaBnZZASd-aMTaSyWEQ-PC2`. A tip about it is an OOBI record
(target, URL, date). Two public servers are named as serving its key event log. During the run the second answered with its inception
event, whose identifier is the GLEIF Root's; the first was not fetched:

- `http://5.161.69.25:5623/oobi/EDP1vHcw_wc4M__Fj53-cJaBnZZASd-aMTaSyWEQ-PC2/controller`
- `http://51.161.130.60:5623/oobi/EDP1vHcw_wc4M__Fj53-cJaBnZZASd-aMTaSyWEQ-PC2/controller`

## The wallets

Two Singular vaults, created for this run and kept outside every repository. Only their addresses are published.

| Wallet | Address | Funded with | Funding transaction |
|---|---|---|---|
| first | `addr_test1vznusqyssj7v89nru893enkzq2e2r20y4rppq0pgn3607lgcdh87c` | 200 tADA | `dfd950233594911aefc5ebdb55ea36ac691cdde53660909b3d0c0eb944a6859c` |
| second | `addr_test1vrymvu3l6galad0p2sf0sj2why6jen59vu7ac4cu9gw2xfgavd8sa` | 5 tADA | `b59277f00197e776b467aae1e30458699900afa3501e2479012eb9d5bdf97ea8` |

The preprod faucet cannot be used unattended: its endpoint refuses a request without a key or a captcha. Both wallets
were funded by a transfer from an existing preprod wallet, signed by its key file. The second wallet needs funds because
an edit, a hand-over and a burn pay their fee and their collateral from an ada-only output of the holder's address, and
the tool refuses a holder that has none.

## The policy for the run's fee

For a fee of 1,000,000 lovelace per tip the policy id is `15420dd0a4c0a1a0bf35c575ed7e9825e0e5e381d28552f890a8ec19`.

## The first post, built and checked on preprod, not sent

The post about the GLEIF Root, held by the first wallet and donating the fee, was built against preprod with the main
build and checked with `singular bundle-check`. All ten checks passed (inputs, minimum fee, script integrity, signed
size, execution budget, collateral, balance, payer, validity). Nothing was submitted.

| Quantity | Value |
|---|---|
| Fee | 208,721 lovelace |
| Execution units | memory 36,462 of 17,500,000; steps 11,861,268 of 10,000,000,000 |
| Signed size | 1,145 bytes |
| Donation | 1,000,000 lovelace |
| Bundle transaction identity | `0a4d2b99c371f078c9cd00916e657618c8f9de8a04e5131d9164ed8f699da4ed` |

## The whole sequence on a development chain

`scripts/preprod-run.mjs` makes the development wallets, and signs and submits every step, with `tip-board wallet create`, `sign` and
`submit`; each bundle is also checked against the provider with `singular bundle-check`, which refuses a fee below the minimum
and a placeholder or over-limit execution budget before anything is signed.

`scripts/preprod-run.mjs devnet` plays the run's steps on a development chain with the same build: a post held by the
first wallet, a post held by the second, an edit of the first tip, a hand-over of the second tip to the first wallet
signed by the second, and a burn of the first tip. After each step it reads the board and asks for the changes. Every
step passed its bundle check, the board after each step was compared with the board it should be, and every `changes`
answer listed exactly the steps taken so far. The development chain journey plays the same sequence, with the logs
served locally, so a missing post or a wrong signer fails the continuous integration job.

| Step | Fee (lovelace) | Execution units |
|---|---|---|
| post of the first tip | 208,633 | memory 36,462, steps 11,861,863 |
| post of the second tip, held by the second wallet | 208,765 | memory 36,462, steps 11,861,863 |
| edit of the first tip | 182,925 | none |
| hand-over of the second tip | 183,057 | none |
| burn of the first tip | 196,019 | memory 35,132, steps 11,298,181 |

A burn by a wallet that holds only a tip is refused by the tool: "the address holds no ada-only output to pay the fee
and secure the collateral". At the end the board holds the second tip, now at the first wallet, and the hunter, run with
only the identifier, printed `http://51.161.130.60:5623/oobi/EDP1vHcw_wc4M__Fj53-cJaBnZZASd-aMTaSyWEQ-PC2/controller`,
fetched live from the public server.

## The hunter

The hunter reads the tips about an identifier, fetches each tip's URL, and accepts the first URL whose response begins
with an inception event of that identifier; a page that merely quotes one is rejected. It rejects, by name, a tip whose URL serves another identifier's log, a URL
that cannot be fetched, and content that is not an OOBI record; it fails when no tip is accepted. See
[the command line](command-line.md#find-an-oobi-for-an-identifier-the-hunter). The journey plays its four stories, and
eleven mutants of the hunter are each killed by the checks.

## The run

The run used release 1.0.0 of the tip board and Singular 1.2.0, both built from the release tag, and the two wallets
above. It posted two tips about the GLEIF Root, edited one, handed one over, burned one, and ran the hunter. Every
step passed its bundle check before it was signed, the board after each step was compared with the board it should
be, and every `changes` answer listed exactly the steps taken so far. The script exited 0.

Koios reports every transaction below as in a block, and its fee, donation, signer and execution units are read from
the chain's record of it, not from the tool. The signer is the wallet whose address supplied every input. Both posts
and the burn run the tip policy; the edit and the hand-over run no script. The two posts each donated the policy's fee
of 1,000,000 lovelace to the treasury.

| Step | Transaction | Block | Signer wallet | Fee (lovelace) | Execution units | Donation (lovelace) |
|---|---|---|---|---|---|---|
| post of the first tip | [`e6d20dcbbc08c1ac64aa2e1ccceee7090459926309286c76c967213665b4f4de`](https://preprod.cardanoscan.io/transaction/e6d20dcbbc08c1ac64aa2e1ccceee7090459926309286c76c967213665b4f4de) | 5,528,615 | first | 208,721 | memory 36,462; steps 11,861,268 | 1,000,000 |
| post of the second tip, held by the second wallet | [`57a847636445dd4541fe3a0c5c20f3b1b0e90fcb08aab2abde09276c8be995b8`](https://preprod.cardanoscan.io/transaction/57a847636445dd4541fe3a0c5c20f3b1b0e90fcb08aab2abde09276c8be995b8) | 5,528,617 | first | 208,853 | memory 36,462; steps 11,861,268 | 1,000,000 |
| edit of the first tip | [`f926fbbab84961c48d509da544d287eca2a86800ca9accf61f996ff205d596d8`](https://preprod.cardanoscan.io/transaction/f926fbbab84961c48d509da544d287eca2a86800ca9accf61f996ff205d596d8) | 5,528,619 | first | 183,013 | none | 0 |
| hand-over of the second tip to the first wallet | [`f6b474122376c4fbb380adbc135d32266b3792bf2dd186f578efaa412e529038`](https://preprod.cardanoscan.io/transaction/f6b474122376c4fbb380adbc135d32266b3792bf2dd186f578efaa412e529038) | 5,528,623 | second | 183,145 | none | 0 |
| burn of the first tip | [`6d6d2af06662446568aea8326bc6380248f6661c30969654ae66c31c27027e37`](https://preprod.cardanoscan.io/transaction/6d6d2af06662446568aea8326bc6380248f6661c30969654ae66c31c27027e37) | 5,528,625 | first | 196,107 | memory 35,132; steps 11,297,586 | 0 |

The chain's numbers equal the tool's: the bundle checks reported the same fees and execution units before signing. A
post costs 25,708 lovelace more than an edit or a hand-over, the price of running the policy.

### The board after each step

After each step `read` returned these tips, and `changes` returned the steps taken so far, each with its block.

| After | Tips on the board, by holder | Changes |
|---|---|---|
| post of the first tip | first wallet: the first server's URL, dated 09:00 | the first post |
| post of the second tip | first wallet: the first server's URL, dated 09:00; second wallet: the second server's URL, dated 09:05 | both posts |
| edit of the first tip | first wallet: the first server's URL, dated 10:00; second wallet: the second server's URL, dated 09:05 | both posts, the edit |
| hand-over of the second tip | first wallet: both URLs, the first dated 10:00 and the second 09:05 | both posts, the edit, the hand-over |
| burn of the first tip | first wallet: the second server's URL, dated 09:05 | both posts, the edit, the hand-over, the burn |

At the end of the run the board holds one tip about the GLEIF Root, held by the first wallet, and the two donations,
2,000,000 lovelace in all, went to the treasury.

### The hunter on preprod

The hunter, run on its own with only the identifier against the preprod provider, read that tip, fetched its URL from
the public server, found an inception event of the GLEIF Root as the first event of the response, and printed

```
http://51.161.130.60:5623/oobi/EDP1vHcw_wc4M__Fj53-cJaBnZZASd-aMTaSyWEQ-PC2/controller
```

It exited 0. The script's own final hunter step accepted the same URL.

## Not established

- The hunter does not verify the signatures of the log it fetches; it decides by the identifier of the first event.
- Reads and changes are claims by the provider, without a proof, until the asset index is delivered.
- The run was made once, on preprod, with two wallets and one identifier; no other network was tried, and no failed or
  refused transaction was provoked on preprod.
- Only the second server's URL was fetched, by the hunter, which answered with an inception event of the GLEIF Root. The
  first server's URL was on the board until its tip was burned and was never fetched, so whether it serves the log is
  not established, and nothing here says either server keeps serving it.
