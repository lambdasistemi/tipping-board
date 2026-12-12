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
  unfold policyAccepts
  simp

/-- Given a donation below the fee times the units minted, when the policy runs, then it refuses:
three tips donating two fees are refused (invariant "posting pays the fee"). -/
theorem a_donation_below_the_fee_is_refused (fee : Nat) (mint : Mint) (donation : Option Nat)
    (below : donation.getD 0 < fee * unitsMinted mint) :
    policyAccepts fee mint donation = false := by
  unfold policyAccepts
  simp only [decide_eq_false_iff_not, Nat.not_le]
  exact below

/-- Given a transaction with no donation field, when the policy runs, then the verdict is the one of
a donation of nothing (invariant "posting pays the fee"). -/
theorem a_missing_donation_pays_nothing (fee : Nat) (mint : Mint) :
    policyAccepts fee mint none = policyAccepts fee mint (some 0) := by
  rfl

/-- Given a policy whose fee is nothing, when any mint runs with any donation or none, then it is
accepted (story "a free tip board"). -/
theorem a_free_policy_accepts_any_mint (mint : Mint) (donation : Option Nat) :
    policyAccepts 0 mint donation = true := by
  simp [policyAccepts]

/-- Given an entry and a mint, when the units are counted, then the units of the entry are its
quantity when positive and nothing otherwise, and the fee is charged on them and on the units of
the rest of the mint (invariant "posting pays the fee"). -/
theorem the_units_of_an_entry_are_its_positive_quantity (entry : AssetName × Int) (rest : Mint) :
    unitsMinted (entry :: rest) = unitsOf entry.2 + unitsMinted rest := by
  simp [unitsMinted]

/-- Given a positive quantity, when the units are counted, then they are that quantity: one entry
of quantity n mints n units (invariant "posting pays the fee"). -/
theorem a_positive_quantity_is_that_many_units (quantity : Int) (positive : 0 < quantity) :
    unitsOf quantity = quantity.toNat := by
  simp [unitsOf, positive]

/-- Given three tips under one name, as one entry of quantity three, when the policy runs, then a
donation of three fees is accepted and a donation of two fees is refused (story "post three tips
under one name"; invariant "posting pays the fee"). -/
theorem three_tips_under_one_name_pay_three_fees (fee : Nat) (name : AssetName) :
    policyAccepts fee [(name, 3)] (some (3 * fee)) = true ∧
      (0 < fee → policyAccepts fee [(name, 3)] (some (2 * fee)) = false) := by
  refine ⟨?_, fun positive => ?_⟩
  · simp [policyAccepts, unitsMinted, unitsOf, Nat.mul_comm]
  · simp [policyAccepts, unitsMinted, unitsOf]
    omega

/-! ### Burning is free -/

/-- Given a mint of no positive quantity, when the policy runs with any donation or none, then it
is accepted (invariant "burning is free"). -/
theorem burning_is_free (fee : Nat) (mint : Mint) (donation : Option Nat)
    (burns : ∀ entry ∈ mint, entry.2 ≤ 0) :
    policyAccepts fee mint donation = true := by
  have zero : ∀ m : Mint, (∀ entry ∈ m, entry.2 ≤ 0) → unitsMinted m = 0 := by
    intro m hm
    induction m with
    | nil => rfl
    | cons entry rest ih =>
      have head := hm entry (by simp)
      have tail := ih (fun x hx => hm x (by simp [hx]))
      have none : unitsOf entry.2 = 0 := by
        unfold unitsOf
        simp
        omega
      simp only [unitsMinted, List.map_cons, List.sum_cons] at tail ⊢
      omega
  simp [policyAccepts, zero mint burns]

/-- Given a mint and one more entry that burns, when the policy runs, then its verdict is the one of
the mint alone: units burned neither pay nor offset the fee of units minted (story "burn and post
together"). -/
theorem burned_units_do_not_offset_minted_units (fee : Nat) (mint : Mint) (name : AssetName)
    (quantity : Int) (burns : quantity ≤ 0) (donation : Option Nat) :
    policyAccepts fee (mint ++ [(name, quantity)]) donation = policyAccepts fee mint donation := by
  have zero : unitsOf quantity = 0 := by
    unfold unitsOf
    simp
    omega
  simp [policyAccepts, unitsMinted, zero]

/-! ### Names are not judged -/

/-- Given two mints with the same quantities in the same order, whatever their asset names, when
the policy runs on each with the same donation, then the verdicts are the same: any name, empty,
short or long, and units of one name or of several (invariant "names are not judged"). -/
theorem names_are_not_judged (fee : Nat) (mint₁ mint₂ : Mint) (donation : Option Nat)
    (same : mint₁.map (·.2) = mint₂.map (·.2)) :
    policyAccepts fee mint₁ donation = policyAccepts fee mint₂ donation := by
  have units : ∀ mint : Mint, unitsMinted mint = ((mint.map (·.2)).map unitsOf).sum := by
    intro mint
    simp [unitsMinted, List.map_map, Function.comp_def]
  unfold policyAccepts
  rw [units mint₁, units mint₂, same]

/-! ### The policy agrees with the model -/

theorem addUnit_names_mem (name : AssetName) (mint : Mint) (x : AssetName) :
    x ∈ (addUnit name mint).map (·.1) ↔ x ∈ mint.map (·.1) ∨ x = name := by
  induction mint with
  | nil => simp [addUnit]
  | cons entry rest ih =>
    by_cases h : entry.1 = name
    · rw [addUnit, if_pos h]
      simp only [List.map_cons, List.mem_cons]
      constructor
      · intro hx
        exact Or.inl hx
      · rintro (hx | hx)
        · exact hx
        · exact Or.inl (hx.trans h.symm)
    · rw [addUnit, if_neg h]
      simp only [List.map_cons, List.mem_cons, ih]
      exact or_assoc.symm

theorem addUnit_names_nodup (name : AssetName) (mint : Mint) (nodup : (mint.map (·.1)).Nodup) :
    ((addUnit name mint).map (·.1)).Nodup := by
  induction mint with
  | nil => simp [addUnit]
  | cons entry rest ih =>
    rw [List.map_cons, List.nodup_cons] at nodup
    unfold addUnit
    by_cases h : entry.1 = name
    · simpa [h] using nodup
    · simp only [h, if_false, List.map_cons, List.nodup_cons]
      refine ⟨?_, ih nodup.2⟩
      rw [addUnit_names_mem]
      rintro (m | m)
      · exact nodup.1 m
      · exact h m

theorem addUnit_nonnegative (name : AssetName) (mint : Mint) (nonneg : ∀ entry ∈ mint, 0 ≤ entry.2) :
    ∀ entry ∈ addUnit name mint, 0 ≤ entry.2 := by
  induction mint with
  | nil =>
    intro entry hentry
    simp [addUnit] at hentry
    rw [hentry]
    show (0 : Int) ≤ 1
    omega
  | cons head rest ih =>
    unfold addUnit
    by_cases h : head.1 = name
    · simp only [h, if_true]
      intro entry hentry
      rcases List.mem_cons.1 hentry with rfl | m
      · have := nonneg head (by simp)
        simp only [h]
        omega
      · exact nonneg entry (List.mem_cons_of_mem _ m)
    · simp only [h, if_false]
      intro entry hentry
      rcases List.mem_cons.1 hentry with rfl | m
      · exact nonneg entry (by simp)
      · exact ih (fun x hx => nonneg x (List.mem_cons_of_mem _ hx)) entry m

theorem addUnit_adds_one_unit (name : AssetName) (mint : Mint) (nonneg : ∀ entry ∈ mint, 0 ≤ entry.2) :
    unitsMinted (addUnit name mint) = unitsMinted mint + 1 := by
  induction mint with
  | nil => simp [addUnit, unitsMinted, unitsOf]
  | cons head rest ih =>
    have headNonneg := nonneg head (by simp)
    have tail := ih (fun x hx => nonneg x (List.mem_cons_of_mem _ hx))
    unfold addUnit
    by_cases h : head.1 = name
    · simp only [h, if_true]
      have step : unitsOf (head.2 + 1) = unitsOf head.2 + 1 := by
        unfold unitsOf
        split <;> split <;> omega
      simp only [unitsMinted, List.map_cons, List.sum_cons] at step ⊢
      omega
    · simp only [h, if_false]
      simp only [unitsMinted, List.map_cons, List.sum_cons] at tail ⊢
      omega

theorem ledger_mint_invariant (outs : List Out) (acc : Mint)
    (nonneg : ∀ entry ∈ acc, 0 ≤ entry.2) (nodup : (acc.map (·.1)).Nodup) :
    unitsMinted (outs.foldl (fun mint o => addUnit o.name mint) acc) = unitsMinted acc + outs.length
      ∧ ((outs.foldl (fun mint o => addUnit o.name mint) acc).map (·.1)).Nodup := by
  induction outs generalizing acc with
  | nil => exact ⟨by simp, nodup⟩
  | cons o os ih =>
    have next := ih (addUnit o.name acc) (addUnit_nonnegative o.name acc nonneg)
      (addUnit_names_nodup o.name acc nodup)
    simp only [List.foldl_cons, List.length_cons]
    refine ⟨?_, next.2⟩
    rw [next.1, addUnit_adds_one_unit o.name acc nonneg]
    omega

theorem the_policy_agrees_for_any_mint_of_the_posted_units (p : Params) (ev : Evidence)
    (b : Board) (outs : List Out) (donation : Nat) (mint : Mint)
    (units : unitsMinted mint = outs.length) :
    policyAccepts p.fee mint (some donation) = true ↔
      refusalOf (stepFn p ev b (.post outs donation)) ≠ some .donationBelowFee := by
  rw [policy_accepts_exactly_when_the_donation_covers_the_fee, units]
  cases outs with
  | nil => simp [stepFn, refusalOf]
  | cons o os =>
    have notEmpty : (o :: os).isEmpty = false := rfl
    by_cases below : donation < p.fee * ((o :: os).length)
    · simp only [stepFn, notEmpty, below, Option.getD_some]
      simp [refusalOf]
      simp only [List.length_cons] at below
      omega
    · simp only [stepFn, notEmpty, below, Option.getD_some]
      simp [refusalOf]
      simp only [List.length_cons] at below
      omega

/-- Given outputs to post, when the policy runs on the mint of the post, then it mints one unit per
output. -/
theorem posting_mints_one_unit_per_tip (outs : List Out) :
    unitsMinted (postMint outs) = outs.length := by
  induction outs with
  | nil => simp [unitsMinted, postMint]
  | cons o os ih =>
    have one : unitsOf 1 = 1 := by decide
    simp only [postMint, unitsMinted, List.map_cons, List.sum_cons, List.length_cons] at ih ⊢
    omega

/-- Given a post of any outputs with any donation on any board, when the policy runs on the mint of
the post, then its verdict is the model's fee verdict: accepted exactly when the model does not
refuse the post for a donation below the fee (invariant "the policy agrees with the model"). -/
theorem the_policy_agrees_with_the_model_on_a_post (p : Params) (ev : Evidence) (b : Board)
    (outs : List Out) (donation : Nat) :
    policyAccepts p.fee (postMint outs) (some donation) = true ↔
      refusalOf (stepFn p ev b (.post outs donation)) ≠ some .donationBelowFee := by
  exact the_policy_agrees_for_any_mint_of_the_posted_units p ev b outs donation _
    (posting_mints_one_unit_per_tip outs)

/-- Given a burn of any tip with any donation on any board, when the policy runs on the mint of the
burn, then its verdict is the model's fee verdict: accepted, and the model never refuses a burn for
a donation below the fee (invariant "the policy agrees with the model"). -/
theorem the_policy_agrees_with_the_model_on_a_burn (p : Params) (ev : Evidence) (b : Board)
    (r : TipId) (donation : Nat) :
    policyAccepts p.fee (burnMint b r) (some donation) = true ↔
      refusalOf (stepFn p ev b (.burn r donation)) ≠ some .donationBelowFee := by
  have free : policyAccepts p.fee (burnMint b r) (some donation) = true := by
    apply burning_is_free
    intro entry hentry
    unfold burnMint at hentry
    cases hg : b.get r <;> simp [hg] at hentry
    · rw [hentry]
      show (-1 : Int) ≤ 0
      omega
  rw [free]
  simp only [stepFn, true_iff]
  cases hg : b.get r with
  | none => simp [refusalOf]
  | some t =>
    cases hh : holderRefusal ev t with
    | none => simp [hh, refusalOf]
    | some why =>
      have named : why = .holderDidNotAuthorize := by
        unfold holderRefusal at hh
        split at hh <;> simp_all
      subst named
      simp [hh, refusalOf]

/-! ### The mint as the ledger presents it -/

/-- Given outputs to post, when their mint is presented as the ledger does, one entry per asset
name, then no name appears twice. -/
theorem the_ledger_mint_of_a_post_has_distinct_names (outs : List Out) :
    ((ledgerPostMint outs).map (·.1)).Nodup := by
  exact (ledger_mint_invariant outs [] (by simp) (by simp)).2

/-- Given outputs to post, when their mint is presented as the ledger does, then it mints one unit
per output, however many share a name. -/
theorem the_ledger_mint_of_a_post_has_one_unit_per_tip (outs : List Out) :
    unitsMinted (ledgerPostMint outs) = outs.length := by
  have := (ledger_mint_invariant outs [] (by simp) (by simp)).1
  simpa [unitsMinted] using this

/-- Given a post of any outputs, however many share an asset name, with any donation on any board,
when the policy runs on the mint of the post as the ledger presents it, then its verdict is the
model's fee verdict (invariant "the policy agrees with the model"). -/
theorem the_policy_agrees_with_the_model_on_a_ledger_post (p : Params) (ev : Evidence)
    (b : Board) (outs : List Out) (donation : Nat) :
    policyAccepts p.fee (ledgerPostMint outs) (some donation) = true ↔
      refusalOf (stepFn p ev b (.post outs donation)) ≠ some .donationBelowFee := by
  exact the_policy_agrees_for_any_mint_of_the_posted_units p ev b outs donation _
    (the_ledger_mint_of_a_post_has_one_unit_per_tip outs)

end TipBoard
