import TipBoard.Support

/-! Guarantees of the tip board (`TipBoard`), one theorem per invariant row of
`specs/001-tip-board/spec.md`, then the inversions. Each comment is a story: Given, When, Then.
Requirement ids R1 to R5 are those of the specification. Every guarantee is stated for every
parameter record `p` (R5): every fee. The ledger of single-guard mutants is
`lean/TIP-BOARD-MUTANTS.md`.

Outside the model, and so outside these guarantees: wallet outputs that bundle several tip asset
units or hold one without an inline datum (the policy runs only when tip assets are minted or
burned and cannot prevent them), how a hunter discovers, reads and ranks tips, minimum ADA and
transaction fees, and the meaning of a tip's content. -/
namespace TipBoard

/-! ### Posting (R1) -/

/-- Given a post, when it is accepted, then it has at least one tip and the transaction's treasury
donation is at least the fee for each tip asset it mints (story 1, story 3; invariant "posting pays
the fee"; R1). -/
theorem posting_pays_the_fee (p : Params) (ev : Evidence) (b b' : Board) (outs : List Out)
    (donation : Nat) (h : stepFn p ev b (.post outs donation) = .ok b') :
    outs ≠ [] ∧ p.fee * outs.length ≤ donation := by
  obtain ⟨hne, hfee, _⟩ := (post_ok_iff p ev b b' outs donation).1 h
  exact ⟨hne, hfee⟩

/-- Given tips and a donation, when they are posted, then the step is accepted exactly when there
is at least one tip and the donation is at least the fee for each, and the board gains them (R1). -/
theorem post_accepted_exactly_when_the_donation_covers_the_fee (p : Params) (ev : Evidence)
    (b b' : Board) (outs : List Out) (donation : Nat) :
    stepFn p ev b (.post outs donation) = .ok b' ↔
      outs ≠ [] ∧ p.fee * outs.length ≤ donation ∧ b' = b.addAll outs := by
  exact post_ok_iff p ev b b' outs donation

/-- Given at least one tip and a donation below the fee for each tip asset, when they are posted,
then the step is refused `the treasury donation is below the fee for the tips posted`: three tips
donating two fees are refused (story 4, story 5; invariant "posting pays the fee"; R1). -/
theorem post_below_the_fee_refused (p : Params) (ev : Evidence) (b : Board) (outs : List Out)
    (donation : Nat) (some : outs ≠ []) (below : donation < p.fee * outs.length) :
    stepFn p ev b (.post outs donation) = .error .donationBelowFee := by
  have hne : outs.isEmpty = false := by cases outs <;> simp_all
  simp [stepFn, hne, below]

/-- Given no tip, when a post is made with any donation, then it is refused `nothing to post` (R1,
R4). -/
theorem post_of_nothing_refused (p : Params) (ev : Evidence) (b : Board) (donation : Nat) :
    stepFn p ev b (.post [] donation) = .error .nothingToPost := by
  simp [stepFn]

/-- Given a board whose fee is nothing, when tips are posted with no donation, then the step is
accepted: the fee is any natural number, with no condition on it (R5). -/
theorem a_free_tip_board_posts_without_a_donation (p : Params) (ev : Evidence) (b : Board)
    (outs : List Out) (some : outs ≠ []) (free : p.fee = 0) :
    stepFn p ev b (.post outs 0) = .ok (b.addAll outs) := by
  exact (post_ok_iff p ev b _ outs 0).2 ⟨some, by simp [free], rfl⟩

/-- Given an accepted post, when the board is read, then it has the tips it had and, after them,
one tip per output under consecutive new identities, and the next identity moves past them (R1,
R3). -/
theorem post_adds_exactly_its_tips (b : Board) (outs : List Out) :
    (b.addAll outs).tips = b.tips ++ Board.fresh b.next outs
      ∧ (b.addAll outs).next = b.next + outs.length := by
  exact addAll_tips b outs

/-- Given an accepted step, when the tip asset units are counted, then the live units after the
step plus the units it burns are the live units before plus the units it mints, and a post has
paid the fee for every unit it mints: each posted tip mints one unit and pays one fee, each burn
removes one tip and one unit (invariant "every tip asset paid for"; R1). -/
theorem every_tip_asset_is_paid_for (p : Params) (b : Board) (reach : Reach p b)
    (ev : Evidence) (b' : Board) (a : Action) (h : stepFn p ev b a = .ok b') :
    b'.tips.length + assetsBurned a = b.tips.length + assetsMinted a
      ∧ ∀ outs d, a = .post outs d → p.fee * assetsMinted a ≤ d := by
  cases a with
  | post outs d =>
    obtain ⟨_, hfee, rfl⟩ := (post_ok_iff p ev b b' outs d).1 h
    refine ⟨?_, ?_⟩
    · simp [assetsBurned, assetsMinted, (addAll_tips b outs).1, fresh_length]
    · intro o' d' he
      injection he with h1 h2
      subst h1 h2
      simpa [assetsMinted] using hfee
  | edit r c =>
    obtain ⟨t, _, _, rfl⟩ := (edit_ok_iff p ev b b' r c).1 h
    exact ⟨by simp [assetsBurned, assetsMinted, Board.setContent], fun _ _ he => by cases he⟩
  | handOver r hh =>
    obtain ⟨t, _, _, rfl⟩ := (handOver_ok_iff p ev b b' r hh).1 h
    exact ⟨by simp [assetsBurned, assetsMinted, Board.setHolder], fun _ _ he => by cases he⟩
  | burn r d =>
    obtain ⟨t, hg, _, rfl⟩ := (burn_ok_iff p ev b b' r d).1 h
    have := remove_length b (reach_good p b reach) r t hg
    exact ⟨by simp [assetsBurned, assetsMinted]; omega, fun _ _ he => by cases he⟩

/-! ### The tip's content, asset name and holder are not judged on a post (R1) -/

/-- Given two posts of the same number of tips with the same donation, whatever their holders,
asset names and contents, when each is made, then the verdicts and refusal names are the same; and
given two edits with any contents or two hand-overs to any wallets of one tip, the verdicts are
the same too: only the fee, the donation and the holder's authorization decide, never the content
nor whether it names the identifier whose hash is the asset name (invariant "tip content not
judged"; story 8; R1, R2). -/
theorem outcome_does_not_depend_on_the_content (p : Params) (ev : Evidence) (b : Board)
    (outs₁ outs₂ : List Out) (donation : Nat) (r : TipId) (c₁ c₂ : String) (h₁ h₂ : Holder)
    (same : outs₁.length = outs₂.length) :
    refusalOf (stepFn p ev b (.post outs₁ donation)) = refusalOf (stepFn p ev b (.post outs₂ donation))
    ∧ refusalOf (stepFn p ev b (.edit r c₁)) = refusalOf (stepFn p ev b (.edit r c₂))
    ∧ refusalOf (stepFn p ev b (.handOver r h₁)) = refusalOf (stepFn p ev b (.handOver r h₂)) := by
  refine ⟨?_, ?_, ?_⟩
  · have hemp : outs₁.isEmpty = outs₂.isEmpty := by
      cases outs₁ <;> cases outs₂ <;> simp_all
    simp only [stepFn, hemp, same]
    by_cases h1 : outs₂.isEmpty = true <;> by_cases h2 : donation < p.fee * outs₂.length <;>
      simp [h1, h2, refusalOf]
  · simp only [stepFn]
    cases hg : b.get r with
    | none => simp [hg]
    | some t => cases hh : holderRefusal ev t <;> simp [hg, hh, refusalOf]
  · simp only [stepFn]
    cases hg : b.get r with
    | none => simp [hg]
    | some t => cases hh : holderRefusal ev t <;> simp [hg, hh, refusalOf]

/-- Given a board that holds a tip and a post of one tip under the same asset name whose donation
covers the fee, when it is posted, then it is accepted as its own tip: a post is never refused
because a tip asset with the same name exists (invariant "many tips per target"; story 12; R1). -/
theorem existing_asset_name_does_not_prevent_a_post (p : Params) (ev : Evidence) (b : Board)
    (t : Tip) (_live : t ∈ b.tips) (o : Out) (same : o.name = t.name) (donation : Nat)
    (covered : p.fee ≤ donation) :
    stepFn p ev b (.post [o] donation) = .ok (b.addAll [o]) := by
  exact (post_ok_iff p ev b _ [o] donation).2 ⟨by simp, by simpa using covered, rfl⟩

/-- Given a reachable board and a post of two tips under one asset name, when it is accepted, then
both tips live side by side under two identities, as two units of one asset whatever their holders
and contents (invariant "many tips per target"; story 12; R1, R3). -/
theorem two_tips_for_one_target_live_side_by_side (p : Params) (b : Board)
    (reach : Reach p b) (ev : Evidence) (b' : Board) (o₁ o₂ : Out) (donation : Nat)
    (same : o₁.name = o₂.name)
    (h : stepFn p ev b (.post [o₁, o₂] donation) = .ok b') :
    ∃ t₁ t₂, b'.get b.next = some t₁ ∧ b'.get (b.next + 1) = some t₂
      ∧ t₁.ref ≠ t₂.ref ∧ t₁.name = t₂.name ∧ t₁.content = o₁.content
      ∧ t₂.content = o₂.content := by
  obtain ⟨_, _, rfl⟩ := (post_ok_iff p ev b b' [o₁, o₂] donation).1 h
  have g' := good_post p ev b _ [o₁, o₂] donation (reach_good p b reach) h
  obtain ⟨he, _⟩ := addAll_tips b [o₁, o₂]
  have m1 : (⟨b.next, o₁.holder, o₁.name, o₁.content⟩ : Tip) ∈ (b.addAll [o₁, o₂]).tips := by
    rw [he]; simp [Board.fresh]
  have m2 : (⟨b.next + 1, o₂.holder, o₂.name, o₂.content⟩ : Tip)
      ∈ (b.addAll [o₁, o₂]).tips := by
    rw [he]; simp [Board.fresh]
  exact ⟨_, _, get_of_mem m1 g'.1, get_of_mem m2 g'.1,
    show b.next ≠ b.next + 1 by omega, same, rfl, rfl⟩

/-! ### The holder's acts (R2) -/

/-- Given a live tip whose holder did not authorize the transaction, when it is edited, handed
over or burned, then the step is refused `the holder did not authorize`: only the holder edits,
hands over or burns (story 7, story 11; invariant "only the holder edits, hands over or burns";
R2). -/
theorem only_the_holder_edits_hands_over_or_burns (p : Params) (ev : Evidence) (b : Board)
    (r : TipId) (t : Tip) (present : b.get r = some t) (unauthorized : ev.authorizes t.holder = false)
    (c : String) (h : Holder) (d : Nat) :
    stepFn p ev b (.edit r c) = .error .holderDidNotAuthorize
    ∧ stepFn p ev b (.handOver r h) = .error .holderDidNotAuthorize
    ∧ stepFn p ev b (.burn r d) = .error .holderDidNotAuthorize := by
  exact ⟨edit_refused p ev b r c t present unauthorized,
    handOver_refused p ev b r h t present unauthorized, burn_refused p ev b r d t present unauthorized⟩

/-- Given a tip that is not live, when it is edited, handed over or burned, then the step is
refused `no such tip` (R2, R4). -/
theorem action_on_a_missing_tip_refused (p : Params) (ev : Evidence) (b : Board) (r : TipId)
    (missing : b.get r = none) (c : String) (h : Holder) (d : Nat) :
    stepFn p ev b (.edit r c) = .error .noSuchTip
    ∧ stepFn p ev b (.handOver r h) = .error .noSuchTip
    ∧ stepFn p ev b (.burn r d) = .error .noSuchTip := by
  simp [stepFn, missing]

/-- Given a live tip whose holder authorized the transaction, when it is edited with any content,
then the step is accepted and the content becomes the tip's (story 6; R2). -/
theorem edit_with_any_content_replaces (p : Params) (ev : Evidence) (b : Board) (r : TipId)
    (t : Tip) (present : b.get r = some t) (authorized : ev.authorizes t.holder = true)
    (c : String) :
    stepFn p ev b (.edit r c) = .ok (b.setContent r c) := by
  exact (edit_ok_iff p ev b _ r c).2 ⟨t, present, authorized, rfl⟩

/-- Given an accepted edit, when its tip is read, then it has the same identity, holder and asset
name as before and the new content (R2). -/
theorem accepted_edit_changes_only_the_content (p : Params) (ev : Evidence) (b b' : Board)
    (r : TipId) (c : String) (h : stepFn p ev b (.edit r c) = .ok b') :
    ∃ t t', b.get r = some t ∧ b'.get r = some t' ∧ t'.ref = t.ref ∧ t'.holder = t.holder
      ∧ t'.name = t.name ∧ t'.content = c := by
  obtain ⟨t, hg, _, rfl⟩ := (edit_ok_iff p ev b b' r c).1 h
  exact ⟨t, { t with content := c }, hg, get_setContent b r c t hg, rfl, rfl, rfl, rfl⟩

/-- Given a live tip whose holder authorized the transaction, when it is handed over to any
wallet, then the step is accepted and the wallet becomes the tip's holder (story 9; R2). -/
theorem hand_over_to_any_wallet_moves_the_tip (p : Params) (ev : Evidence) (b : Board)
    (r : TipId) (t : Tip) (present : b.get r = some t) (authorized : ev.authorizes t.holder = true)
    (h : Holder) :
    stepFn p ev b (.handOver r h) = .ok (b.setHolder r h) := by
  exact (handOver_ok_iff p ev b _ r h).2 ⟨t, present, authorized, rfl⟩

/-- Given an accepted hand-over to a wallet, when the tip is edited afterwards, then the edit is
accepted exactly when the new holder authorizes the transaction: control follows the asset, the
new holder acts and the old one, unless it authorizes as the new holder, cannot (story 9;
invariant "a hand-over moves control"; R2). -/
theorem after_a_hand_over_control_follows_the_asset (p : Params) (ev₀ : Evidence)
    (b b' : Board) (r : TipId) (h : Holder)
    (handed : stepFn p ev₀ b (.handOver r h) = .ok b') (ev : Evidence) (c : String) (b'' : Board) :
    stepFn p ev b' (.edit r c) = .ok b'' ↔ ev.authorizes h = true ∧ b'' = b'.setContent r c := by
  obtain ⟨t, hg, _, rfl⟩ := (handOver_ok_iff p ev₀ b b' r h).1 handed
  rw [edit_ok_iff]
  constructor
  · rintro ⟨t', hg', hauth, hb⟩
    rw [get_setHolder b r h t hg] at hg'
    cases hg'
    exact ⟨hauth, hb⟩
  · rintro ⟨hauth, hb⟩
    exact ⟨{ t with holder := h }, get_setHolder b r h t hg, hauth, hb⟩

/-- Given an accepted hand-over to a wallet, when the old holder alone authorizes a later burn, the
transaction not being authorized by the new holder, then the burn is refused: the old holder keeps
no control (story 9; invariant "a hand-over moves control"; R2). -/
theorem the_old_holder_cannot_burn_after_a_hand_over (p : Params) (ev₀ : Evidence)
    (b b' : Board) (r : TipId) (h : Holder)
    (handed : stepFn p ev₀ b (.handOver r h) = .ok b') (ev : Evidence)
    (not_new : ev.authorizes h = false) (d : Nat) :
    stepFn p ev b' (.burn r d) = .error .holderDidNotAuthorize := by
  obtain ⟨t, hg, _, rfl⟩ := (handOver_ok_iff p ev₀ b b' r h).1 handed
  exact burn_refused p ev _ r d { t with holder := h } (get_setHolder b r h t hg) not_new

/-! ### Burning (R2) -/

/-- Given a burn of a live tip, when it is made with any donation, then the outcome is the same:
a burn needs no donation and returns nothing, whatever the transaction donates (story 10;
invariant "burning returns no fee"; R2). -/
theorem burn_does_not_read_the_donation (p : Params) (ev : Evidence) (b : Board) (r : TipId)
    (d₁ d₂ : Nat) : stepFn p ev b (.burn r d₁) = stepFn p ev b (.burn r d₂) := by
  simp [stepFn]

/-- Given a live tip whose holder authorized the transaction, when it is burned, then the step is
accepted with no donation, the tip is gone and nothing else on the board changes: the board owes
nothing back, and the holder keeps the output's value, as with any output (story 10; invariant
"burning returns no fee"; R2). -/
theorem burn_by_the_holder_needs_no_donation (p : Params) (ev : Evidence) (b : Board)
    (r : TipId) (t : Tip) (present : b.get r = some t) (authorized : ev.authorizes t.holder = true) :
    stepFn p ev b (.burn r 0) = .ok (b.remove r) := by
  exact (burn_ok_iff p ev b _ r 0).2 ⟨t, present, authorized, rfl⟩

/-- Given an accepted burn, when the board is read, then the tip is gone (story 10; R2). -/
theorem burned_tip_is_gone (p : Params) (ev : Evidence) (b b' : Board) (r : TipId) (d : Nat)
    (h : stepFn p ev b (.burn r d) = .ok b') : b'.get r = none := by
  obtain ⟨t, hg, hu, rfl⟩ := (burn_ok_iff p ev b b' r d).1 h
  unfold Board.get Board.remove
  apply List.find?_eq_none.2
  intro x hx
  have := (List.mem_filter.1 hx).2
  simpa using this

/-! ### Tips kept (R3) -/

/-- Given a reachable board, when its tips are listed, then no identity appears twice and every
identity is below the next one to give: two tips are never confused, whatever their asset names,
holders and contents. -/
theorem reachable_tips_have_distinct_identities (p : Params) (b : Board) (reach : Reach p b) :
    (b.tips.map (·.ref)).Nodup ∧ ∀ t ∈ b.tips, t.ref < b.next := by
  exact reach_good p b reach

/-- Given an accepted step, when a tip the step does not name is read, then it is on the board
after exactly when it was before, identical: a step changes the tips it names and no others (story
12; invariant "other tips untouched"; R3). -/
theorem other_tips_untouched (p : Params) (ev : Evidence) (b b' : Board) (a : Action)
    (h : stepFn p ev b a = .ok b') (t : Tip) (other : t.ref ∉ touched b a) :
    t ∈ b'.tips ↔ t ∈ b.tips := by
  exact frame p ev b b' a h t other

/-! ### Inversions -/

/-- Every accepted step is a guarded case: a post of at least one tip whose donation covers the
fee for each, or an edit, a hand-over or a burn of a live tip whose holder authorized the
transaction. -/
theorem every_accepted_step_is_a_guarded_case (p : Params) (ev : Evidence) (b b' : Board)
    (a : Action) (h : stepFn p ev b a = .ok b') :
    (∃ outs d, a = .post outs d ∧ outs ≠ [] ∧ p.fee * outs.length ≤ d ∧ b' = b.addAll outs) ∨
    (∃ r c t, a = .edit r c ∧ b.get r = some t ∧ ev.authorizes t.holder = true
        ∧ b' = b.setContent r c) ∨
    (∃ r hh t, a = .handOver r hh ∧ b.get r = some t ∧ ev.authorizes t.holder = true
        ∧ b' = b.setHolder r hh) ∨
    (∃ r d t, a = .burn r d ∧ b.get r = some t ∧ ev.authorizes t.holder = true
        ∧ b' = b.remove r) := by
  cases a with
  | post outs d =>
    obtain ⟨hne, hfee, hb⟩ := (post_ok_iff p ev b b' outs d).1 h
    exact Or.inl ⟨outs, d, rfl, hne, hfee, hb⟩
  | edit r c =>
    obtain ⟨t, hg, hu, hb⟩ := (edit_ok_iff p ev b b' r c).1 h
    exact Or.inr (Or.inl ⟨r, c, t, rfl, hg, hu, hb⟩)
  | handOver r hh =>
    obtain ⟨t, hg, hu, hb⟩ := (handOver_ok_iff p ev b b' r hh).1 h
    exact Or.inr (Or.inr (Or.inl ⟨r, hh, t, rfl, hg, hu, hb⟩))
  | burn r d =>
    obtain ⟨t, hg, hu, hb⟩ := (burn_ok_iff p ev b b' r d).1 h
    exact Or.inr (Or.inr (Or.inr ⟨r, d, t, rfl, hg, hu, hb⟩))

/-- Every refusal is reached: each named refusal has parameters, evidence, a reachable board and a
step refused with exactly that name (R4). -/
theorem every_refusal_name_is_reachable :
    ∀ why : Refusal, ∃ (p : Params) (ev : Evidence) (b : Board) (a : Action),
      Reach p b ∧ refusalOf (stepFn p ev b a) = some why := by
  open Examples in
  intro why
  cases why
  · exact ⟨pOn, ev0, b0, .post [] 0, reach_b0 _, by decide⟩
  · exact ⟨pOn, ev0, b0, .post [oGood] 0, reach_b0 _, by decide⟩
  · exact ⟨pOn, ev0, b0, .edit 0 "x", reach_b0 _, by decide⟩
  · exact ⟨pOn, evNone, b1, .edit 0 "x", reach_b1, by decide⟩

/-- Refusal names are distinct, so a refusal is told apart by its name (R4). -/
theorem refusal_names_are_distinct (x y : Refusal) (h : x.name = y.name) : x = y := by
  cases x <;> cases y <;> first | rfl | (exfalso; revert h; decide)

end TipBoard

#print axioms TipBoard.posting_pays_the_fee
#print axioms TipBoard.after_a_hand_over_control_follows_the_asset
#print axioms TipBoard.every_refusal_name_is_reachable
#print axioms TipBoard.outcome_does_not_depend_on_the_content
