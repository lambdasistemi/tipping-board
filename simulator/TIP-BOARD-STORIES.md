# Tip board: the stories to play

The thirteen stories of `specs/001-tip-board/spec.md`, each played on the simulator page
(`docs/simulator/tip-board/index.html`) from the corpus the Lean driver emits. A story is a trunk that
ends where its meaning lands, with forks played from a step in the middle for the refusals and variations
it teaches.

| story | what is played | guarantees it exhibits |
|---|---|---|
| 1 | A controller posts a tip about its own identifier with its agent OOBI, paying the fee | `posting_pays_the_fee`, `post_accepted_exactly_when_the_donation_covers_the_fee` |
| 2 | A third party posts a tip about another identifier with a witness OOBI | `post_accepted_exactly_when_the_donation_covers_the_fee`, `outcome_does_not_depend_on_the_content` |
| 3 | A writer posts three tips in one transaction, donating three fees | `post_adds_exactly_its_tips`, `every_tip_asset_is_paid_for` |
| 4 | A post whose donation is below the fee is refused | `post_below_the_fee_refused`, `posting_pays_the_fee`, `post_of_nothing_refused` |
| 5 | A post of three tips donating two fees is refused | `post_below_the_fee_refused`, `every_tip_asset_is_paid_for` |
| 6 | The holder edits its tip's content | `edit_with_any_content_replaces`, `accepted_edit_changes_only_the_content`, `action_on_a_missing_tip_refused` |
| 7 | An edit by anyone but the holder is refused | `only_the_holder_edits_hands_over_or_burns` |
| 8 | A tip whose content is not an OOBI at all is accepted | `outcome_does_not_depend_on_the_content` |
| 9 | The holder hands its tip to another wallet; the new holder edits it and the old one cannot | `hand_over_to_any_wallet_moves_the_tip`, `after_a_hand_over_control_follows_the_asset`, `the_old_holder_cannot_burn_after_a_hand_over` |
| 10 | The holder burns its tip; it keeps the output's value and gets no fee back | `burn_by_the_holder_needs_no_donation`, `burn_does_not_read_the_donation`, `burned_tip_is_gone` |
| 11 | A burn by anyone but the holder is refused | `only_the_holder_edits_hands_over_or_burns` |
| 12 | Two tips about one target, from two holders, live side by side; editing one leaves the other | `two_tips_for_one_target_live_side_by_side`, `other_tips_untouched`, `existing_asset_name_does_not_prevent_a_post` |
| 13 | A KERI witness is listed with an ordinary tip about the witness's identifier | `post_accepted_exactly_when_the_donation_covers_the_fee`, `a_free_tip_board_posts_without_a_donation` |

The one switch is on the page: the deployment's fee, any natural number of lovelace. A story that sets the
fee shows its value on the control and in the note under it; story 13 runs on a board whose fee is nothing.
Free play posts, edits, hands over and burns tips as a chosen wallet, with free text for the content, and
shows the treasury donation of each post.
