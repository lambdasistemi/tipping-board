import TipBoard.Policy
import TipBoard.Support

/-! Guarantees of the tip asset minting policy (`TipBoard.policyAccepts`), one theorem per
invariant of `specs/002-tip-asset-policy/spec.md`, then the agreement with the tip board model.
Each comment is a story: Given, When, Then. Every guarantee is stated for every fee. The ledger of
single-guard mutants is `lean/TIP-BOARD-MUTANTS.md`. -/
namespace TipBoard

/-! ### Posting pays the fee -/

/-- Given a fee, a mint and a donation, when the policy runs, then it accepts exactly when the
donation is at least the fee times the tip asset units minted: one tip paying the fee and a tip
overpaying are accepted, one lovelace short is refused (invariant "posting pays the fee"). -/
theorem policy_accepts_exactly_when_the_donation_covers_the_fee (fee : Nat) (mint : Mint)
    (donation : Option Nat) :
    policyAccepts fee mint donation = true ↔ fee * unitsMinted mint ≤ donation.getD 0 := by
  sorry

/-- Given a donation below the fee times the units minted, when the policy runs, then it refuses:
three tips donating two fees are refused (invariant "posting pays the fee"). -/
theorem a_donation_below_the_fee_is_refused (fee : Nat) (mint : Mint) (donation : Option Nat)
    (below : donation.getD 0 < fee * unitsMinted mint) :
    policyAccepts fee mint donation = false := by
  sorry

/-- Given a transaction with no donation field, when the policy runs, then the verdict is the one of
a donation of nothing (invariant "posting pays the fee"). -/
theorem a_missing_donation_pays_nothing (fee : Nat) (mint : Mint) :
    policyAccepts fee mint none = policyAccepts fee mint (some 0) := by
  sorry

/-- Given a policy whose fee is nothing, when any mint runs with any donation or none, then it is
accepted (story "a free tip board"). -/
theorem a_free_policy_accepts_any_mint (mint : Mint) (donation : Option Nat) :
    policyAccepts 0 mint donation = true := by
  sorry

/-- Given an entry and a mint, when the units are counted, then the units of the entry are its
quantity when positive and nothing otherwise, and the fee is charged on them and on the units of
the rest of the mint (invariant "posting pays the fee"). -/
theorem the_units_of_an_entry_are_its_positive_quantity (entry : AssetName × Int) (rest : Mint) :
    unitsMinted (entry :: rest) = unitsOf entry.2 + unitsMinted rest := by
  sorry

/-- Given a positive quantity, when the units are counted, then they are that quantity: one entry
of quantity n mints n units (invariant "posting pays the fee"). -/
theorem a_positive_quantity_is_that_many_units (quantity : Int) (positive : 0 < quantity) :
    unitsOf quantity = quantity.toNat := by
  sorry

/-- Given three tips under one name, as one entry of quantity three, when the policy runs, then a
donation of three fees is accepted and a donation of two fees is refused (story "post three tips
under one name"; invariant "posting pays the fee"). -/
theorem three_tips_under_one_name_pay_three_fees (fee : Nat) (name : AssetName) :
    policyAccepts fee [(name, 3)] (some (3 * fee)) = true ∧
      (0 < fee → policyAccepts fee [(name, 3)] (some (2 * fee)) = false) := by
  sorry

/-! ### Burning is free -/

/-- Given a mint of no positive quantity, when the policy runs with any donation or none, then it
is accepted (invariant "burning is free"). -/
theorem burning_is_free (fee : Nat) (mint : Mint) (donation : Option Nat)
    (burns : ∀ entry ∈ mint, entry.2 ≤ 0) :
    policyAccepts fee mint donation = true := by
  sorry

/-- Given a mint and one more entry that burns, when the policy runs, then its verdict is the one of
the mint alone: units burned neither pay nor offset the fee of units minted (story "burn and post
together"). -/
theorem burned_units_do_not_offset_minted_units (fee : Nat) (mint : Mint) (name : AssetName)
    (quantity : Int) (burns : quantity ≤ 0) (donation : Option Nat) :
    policyAccepts fee (mint ++ [(name, quantity)]) donation = policyAccepts fee mint donation := by
  sorry

/-! ### Names are not judged -/

/-- Given two mints with the same quantities in the same order, whatever their asset names, when
the policy runs on each with the same donation, then the verdicts are the same: any name, empty,
short or long, and units of one name or of several (invariant "names are not judged"). -/
theorem names_are_not_judged (fee : Nat) (mint₁ mint₂ : Mint) (donation : Option Nat)
    (same : mint₁.map (·.2) = mint₂.map (·.2)) :
    policyAccepts fee mint₁ donation = policyAccepts fee mint₂ donation := by
  sorry

/-! ### The policy agrees with the model -/

/-- Given outputs to post, when the policy runs on the mint of the post, then it mints one unit per
output. -/
theorem posting_mints_one_unit_per_tip (outs : List Out) :
    unitsMinted (postMint outs) = outs.length := by
  sorry

/-- Given a post of any outputs with any donation on any board, when the policy runs on the mint of
the post, then its verdict is the model's fee verdict: accepted exactly when the model does not
refuse the post for a donation below the fee (invariant "the policy agrees with the model"). -/
theorem the_policy_agrees_with_the_model_on_a_post (p : Params) (ev : Evidence) (b : Board)
    (outs : List Out) (donation : Nat) :
    policyAccepts p.fee (postMint outs) (some donation) = true ↔
      refusalOf (stepFn p ev b (.post outs donation)) ≠ some .donationBelowFee := by
  sorry

/-- Given a burn of any tip with any donation on any board, when the policy runs on the mint of the
burn, then its verdict is the model's fee verdict: accepted, and the model never refuses a burn for
a donation below the fee (invariant "the policy agrees with the model"). -/
theorem the_policy_agrees_with_the_model_on_a_burn (p : Params) (ev : Evidence) (b : Board)
    (r : TipId) (donation : Nat) :
    policyAccepts p.fee (burnMint b r) (some donation) = true ↔
      refusalOf (stepFn p ev b (.burn r donation)) ≠ some .donationBelowFee := by
  sorry

/-! ### The mint as the ledger presents it -/

/-- Given outputs to post, when their mint is presented as the ledger does, one entry per asset
name, then no name appears twice. -/
theorem the_ledger_mint_of_a_post_has_distinct_names (outs : List Out) :
    ((ledgerPostMint outs).map (·.1)).Nodup := by
  sorry

/-- Given outputs to post, when their mint is presented as the ledger does, then it mints one unit
per output, however many share a name. -/
theorem the_ledger_mint_of_a_post_has_one_unit_per_tip (outs : List Out) :
    unitsMinted (ledgerPostMint outs) = outs.length := by
  sorry

/-- Given a post of any outputs, however many share an asset name, with any donation on any board,
when the policy runs on the mint of the post as the ledger presents it, then its verdict is the
model's fee verdict (invariant "the policy agrees with the model"). -/
theorem the_policy_agrees_with_the_model_on_a_ledger_post (p : Params) (ev : Evidence)
    (b : Board) (outs : List Out) (donation : Nat) :
    policyAccepts p.fee (ledgerPostMint outs) (some donation) = true ↔
      refusalOf (stepFn p ev b (.post outs donation)) ≠ some .donationBelowFee := by
  sorry

end TipBoard
