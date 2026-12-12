# Tip board mutant ledger

One single-edit mutant per guard of `lean/TipBoard/Model.lean`. The run is
`node lean/tip-board-mutants.mjs` (inside `nix develop`) and this page is
`node lean/tip-board-mutants-ledger.mjs <run logs>`. The runner applies one edit at a time, builds
the model and the support module, elaborates `TipBoard/Goals.lean` and names each failing declaration
qualified by its file; the unedited tree is the control.

- A mutant is **killed** when at least one declaration fails to build, named by file and declaration.
  An edit that does not apply once, or a model that does not build, is not counted.
- The column "expected theorem" is the theorem the mutant is expected to redden; "guarantee that fails" is what
  the run observed in `TipBoard/Goals.lean`; "other declaration" is a failing declaration of another
  module.
- Ended by: the finite list of 22 edits was exhausted. Killed: 22 of the 22 edits run.
- Runner SHA-256: `3fca9116f412e9c36cd84cde351cfe67bd3ac0c7554a543ab491255fbc3d6c00`
- Model SHA-256 at this page: `364a8b29f5b7744c1bbfd5a03a765ab5821ae7f8f3a5c94b96fb5a9c3fcfc134`
- Goals SHA-256 at this page: `2c5bb411fe64837b50299e6264db95b2fe5c075dc7106df2cc51d5b47ce9c502`
- Reading the columns: a mutant that breaks only a lemma of the support module is killed, because that declaration no longer builds, while no statement of the goals module reddens (the statements are proved through those lemmas, and the run admits the broken lemma so that the goals module can be elaborated at all). Such a row says that the edit is caught by the proofs, not that a guarantee statement is false under it.
- Limits: a finite list of single edits; mutants of the proof lemmas, of the JSON driver and of the
  simulator are outside it (the simulator has its own controls in
  `simulator/tip-board-*-gate.mjs --selftest`). Equivalent mutants are possible.

| id | edit | expected theorem | guarantee that fails | other declaration | result |
|---|---|---|---|---|---|
| TB-01 | a post of no tip is accepted | `post_of_nothing_refused` | `every_refusal_name_is_reachable`, `post_of_nothing_refused` | `TipBoard/Support:theorem post_ok_iff` | killed |
| TB-02 | the fee is not checked on a post | `post_below_the_fee_refused` | `every_refusal_name_is_reachable`, `post_below_the_fee_refused` | `TipBoard/Support:theorem post_ok_iff` | killed |
| TB-03 | the fee is charged once per transaction, not per tip asset | `post_below_the_fee_refused` | `outcome_does_not_depend_on_the_content`, `post_below_the_fee_refused` | `TipBoard/Support:theorem post_ok_iff` | killed |
| TB-04 | the fee is charged for one more tip asset than the post mints | `post_accepted_exactly_when_the_donation_covers_the_fee` | `outcome_does_not_depend_on_the_content`, `post_below_the_fee_refused` | `TipBoard/Support:theorem post_ok_iff`, `TipBoard/Support:theorem reach_b1` | killed |
| TB-05 | a donation above the fee is refused | `post_accepted_exactly_when_the_donation_covers_the_fee` | `outcome_does_not_depend_on_the_content`, `post_below_the_fee_refused` | `TipBoard/Support:theorem post_ok_iff` | killed |
| TB-06 | a post adds nothing to the board | `post_adds_exactly_its_tips` | `outcome_does_not_depend_on_the_content` | `TipBoard/Support:theorem post_ok_iff`, `TipBoard/Support:theorem reach_b1` | killed |
| TB-07 | a post is refused when a tip asset with the same name exists | `existing_asset_name_does_not_prevent_a_post` | `outcome_does_not_depend_on_the_content` | `TipBoard/Support:theorem post_ok_iff` | killed |
| TB-08 | a post with empty content is refused | `outcome_does_not_depend_on_the_content` | `outcome_does_not_depend_on_the_content`, `post_below_the_fee_refused` | `TipBoard/Support:theorem post_ok_iff` | killed |
| TB-09 | an edit does not need the holder | `only_the_holder_edits_hands_over_or_burns` | `every_refusal_name_is_reachable` | `TipBoard/Support:theorem edit_ok_iff`, `TipBoard/Support:theorem edit_refused` | killed |
| TB-10 | a hand-over does not need the holder | `only_the_holder_edits_hands_over_or_burns` | none | `TipBoard/Support:theorem handOver_ok_iff`, `TipBoard/Support:theorem handOver_refused` | killed |
| TB-11 | a burn does not need the holder | `only_the_holder_edits_hands_over_or_burns` | none | `TipBoard/Support:theorem burn_ok_iff`, `TipBoard/Support:theorem burn_refused` | killed |
| TB-12 | anyone authorizes a tip | `only_the_holder_edits_hands_over_or_burns` | `every_refusal_name_is_reachable` | `TipBoard/Support:theorem burn_refused`, `TipBoard/Support:theorem edit_refused`, `TipBoard/Support:theorem handOver_refused`, `TipBoard/Support:theorem holderRefusal_none_iff` | killed |
| TB-13 | an edit changes nothing | `edit_with_any_content_replaces` | `outcome_does_not_depend_on_the_content` | `TipBoard/Support:theorem edit_ok_iff` | killed |
| TB-14 | an edit also resets the holder | `accepted_edit_changes_only_the_content` | none | `TipBoard/Support:theorem get_setContent`, `TipBoard/Support:theorem mem_setContent` | killed |
| TB-15 | an edit replaces every tip | `other_tips_untouched` | none | `TipBoard/Support:theorem frame`, `TipBoard/Support:theorem get_setContent`, `TipBoard/Support:theorem good_edit`, `TipBoard/Support:theorem mem_setContent` | killed |
| TB-16 | a hand-over changes nothing | `hand_over_to_any_wallet_moves_the_tip` | `outcome_does_not_depend_on_the_content` | `TipBoard/Support:theorem handOver_ok_iff` | killed |
| TB-17 | a hand-over hands over every tip | `other_tips_untouched` | none | `TipBoard/Support:theorem frame`, `TipBoard/Support:theorem get_setHolder`, `TipBoard/Support:theorem good_handOver`, `TipBoard/Support:theorem mem_setHolder` | killed |
| TB-18 | a burn removes nothing | `burned_tip_is_gone` | none | `TipBoard/Support:theorem burn_ok_iff` | killed |
| TB-19 | a burn removes every other tip | `other_tips_untouched` | `burned_tip_is_gone` | `TipBoard/Support:theorem frame`, `TipBoard/Support:theorem remove_length` | killed |
| TB-20 | a burn needs a donation | `burn_does_not_read_the_donation` | `action_on_a_missing_tip_refused`, `burn_does_not_read_the_donation` | `TipBoard/Support:theorem burn_ok_iff`, `TipBoard/Support:theorem burn_refused` | killed |
| TB-21 | a post does not move the next identity | `reachable_tips_have_distinct_identities` | none | `TipBoard/Support:theorem addAll_tips`, `TipBoard/Support:theorem reach_b1` | killed |
| TB-22 | an edit of a tip that is not live is accepted | `action_on_a_missing_tip_refused` | `action_on_a_missing_tip_refused`, `every_refusal_name_is_reachable` | `TipBoard/Support:theorem edit_ok_iff` | killed |

## Retirements

The theorems of earlier designs of the tip board, retired when their subject left the model, each with its reason.

| retired declaration | reason |
|---|---|
| the date grammar, instant and comparison theorems, the update-order theorems | the tip board reads no date: the content is opaque |
| the asset-name prefix, the witness-record kind and its switch | the asset name is never read; a witness is listed with an ordinary tip |
| the deposit, its split on burn, the writer key and its signature, the board address, the odd-deposit refusal at deployment | a post pays a fee to the treasury, a tip lives in its holder's wallet and there is no holding script |
