# The simulator

## Who this is for

You want to play the tip board before anything is built on it: post, edit, hand over and burn tips,
change the fee, and watch the guarantees light up.

Open the [tip board simulator](simulator/tip-board/index.html). It plays the thirteen [stories](stories.md)
as trees you can step through and branch from, and it has a free-play form that takes any text as a tip's
content and any wallet as a holder.

```mermaid
flowchart LR
  story["pick a story, or free play"] --> step["step through it, or type a move"]
  step --> verdict["the verdict and the refusal, with the Lean's own answer beside it for a story step"]
  verdict --> lamps["the guarantee that step shows lights up"]
  step --> fee["change the fee: the same play is replayed under it"]
```

Every verdict on the page is computed by a transcription of the Lean step function. For a step of
a story played at the story's own fee, the page also shows whether the Lean's own verdict on the exact
same board, authorization and move agrees. For every move you type that opens a new step, and for any
step after the fee was changed, the page does not ask the Lean and says so: "The Lean was not asked".
A typed move that repeats a step already in the play goes to that step. The
checks that keep it honest run in the repository's continuous integration: the Lean driver's output
must equal the committed and the embedded corpus, the core must replay every row, and every
guarantee row must go red when a violation is fabricated.
