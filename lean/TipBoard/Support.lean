import TipBoard.Model

/-! The invariant of reachable boards and the constants that the statements of
`TipBoardGoals` use. -/
namespace TipBoard

/-- What every board a step produces satisfies: identities are distinct and below the next
identity to give. -/
def Good (b : Board) : Prop :=
  (b.tips.map (·.ref)).Nodup ∧ ∀ t ∈ b.tips, t.ref < b.next

theorem get_some {b : Board} {r : TipId} {t : Tip} (h : b.get r = some t) :
    t ∈ b.tips ∧ t.ref = r := by
  unfold Board.get at h
  have := List.find?_some h
  exact ⟨List.mem_of_find?_eq_some h, by simpa using this⟩

theorem find_of_mem (l : List Tip) (t : Tip) (h : t ∈ l)
    (nodup : (l.map (·.ref)).Nodup) : l.find? (fun x => x.ref == t.ref) = some t := by
  induction l with
  | nil => simp at h
  | cons x xs ih =>
    rw [List.map_cons, List.nodup_cons] at nodup
    by_cases hx : x.ref = t.ref
    · have : x = t := by
        rcases List.mem_cons.1 h with rfl | hm
        · rfl
        · exact absurd (List.mem_map.2 ⟨t, hm, hx.symm⟩) nodup.1
      subst this
      simp
    · have hm : t ∈ xs := by
        rcases List.mem_cons.1 h with rfl | hm
        · exact absurd rfl hx
        · exact hm
      simp [hx, ih hm nodup.2]

theorem get_of_mem {b : Board} {t : Tip} (h : t ∈ b.tips)
    (nodup : (b.tips.map (·.ref)).Nodup) : b.get t.ref = some t :=
  find_of_mem b.tips t h nodup

theorem addAll_tips (b : Board) (outs : List Out) :
    (b.addAll outs).tips = b.tips ++ Board.fresh b.next outs
      ∧ (b.addAll outs).next = b.next + outs.length := by
  induction outs generalizing b with
  | nil => simp [Board.addAll, Board.fresh]
  | cons o os ih =>
    obtain ⟨h1, h2⟩ := ih (b.add o)
    refine ⟨?_, ?_⟩
    · show ((b.add o).addAll os).tips = _
      rw [h1]
      simp [Board.add, Board.fresh]
    · show ((b.add o).addAll os).next = _
      rw [h2]
      simp [Board.add]
      omega

theorem post_ok_iff (p : Params) (ev : Evidence) (b b' : Board) (outs : List Out) (d : Nat) :
    stepFn p ev b (.post outs d) = .ok b' ↔
      outs ≠ [] ∧ p.fee * outs.length ≤ d ∧ b' = b.addAll outs := by
  unfold stepFn
  by_cases he : outs = []
  · subst he; simp
  · have hne : outs.isEmpty = false := by cases outs <;> simp_all
    simp only [hne, Bool.false_eq_true, if_false]
    by_cases hd : d < p.fee * outs.length
    · rw [if_pos hd]
      constructor
      · intro h; cases h
      · intro h; exact absurd h.2.1 (by omega)
    · rw [if_neg hd]
      constructor
      · intro h
        injection h with h
        exact ⟨he, by omega, h.symm⟩
      · rintro ⟨_, _, rfl⟩
        rfl

theorem holderRefusal_none_iff (ev : Evidence) (t : Tip) :
    holderRefusal ev t = none ↔ ev.authorizes t.holder = true := by
  unfold holderRefusal
  cases ev.authorizes t.holder <;> simp

theorem edit_ok_iff (p : Params) (ev : Evidence) (b b' : Board) (r : TipId) (c : String) :
    stepFn p ev b (.edit r c) = .ok b' ↔
      ∃ t, b.get r = some t ∧ ev.authorizes t.holder = true ∧ b' = b.setContent r c := by
  simp only [stepFn]
  cases hg : b.get r with
  | none => simp
  | some t =>
    dsimp only
    cases hu : holderRefusal ev t with
    | some why => simp [hu]; intro h; exact absurd ((holderRefusal_none_iff ev t).2 h) (by rw [hu]; simp)
    | none =>
      constructor
      · intro h
        injection h with h
        exact ⟨t, rfl, (holderRefusal_none_iff ev t).1 hu, h.symm⟩
      · rintro ⟨t', he, _, rfl⟩
        rfl

theorem handOver_ok_iff (p : Params) (ev : Evidence) (b b' : Board) (r : TipId) (h : Holder) :
    stepFn p ev b (.handOver r h) = .ok b' ↔
      ∃ t, b.get r = some t ∧ ev.authorizes t.holder = true ∧ b' = b.setHolder r h := by
  simp only [stepFn]
  cases hg : b.get r with
  | none => simp
  | some t =>
    dsimp only
    cases hu : holderRefusal ev t with
    | some why => simp [hu]; intro h; exact absurd ((holderRefusal_none_iff ev t).2 h) (by rw [hu]; simp)
    | none =>
      constructor
      · intro h'
        injection h' with h'
        exact ⟨t, rfl, (holderRefusal_none_iff ev t).1 hu, h'.symm⟩
      · rintro ⟨t', he, _, rfl⟩
        rfl

theorem burn_ok_iff (p : Params) (ev : Evidence) (b b' : Board) (r : TipId) (d : Nat) :
    stepFn p ev b (.burn r d) = .ok b' ↔
      ∃ t, b.get r = some t ∧ ev.authorizes t.holder = true ∧ b' = b.remove r := by
  simp only [stepFn]
  cases hg : b.get r with
  | none => simp
  | some t =>
    dsimp only
    cases hu : holderRefusal ev t with
    | some why => simp [hu]; intro h; exact absurd ((holderRefusal_none_iff ev t).2 h) (by rw [hu]; simp)
    | none =>
      constructor
      · intro h
        injection h with h
        exact ⟨t, rfl, (holderRefusal_none_iff ev t).1 hu, h.symm⟩
      · rintro ⟨t', he, _, rfl⟩
        rfl

theorem fresh_refs (n : Nat) (outs : List Out) :
    (Board.fresh n outs).map (·.ref) = List.range' n outs.length := by
  induction outs generalizing n with
  | nil => simp [Board.fresh]
  | cons o os ih => simp [Board.fresh, ih, List.range'_succ]

theorem fresh_length (n : Nat) (outs : List Out) :
    (Board.fresh n outs).length = outs.length := by
  induction outs generalizing n with
  | nil => simp [Board.fresh]
  | cons o os ih => simp [Board.fresh, ih]

theorem filter_remove_length (t : Tip) : ∀ (l : List Tip), (l.map (·.ref)).Nodup → t ∈ l →
    (l.filter fun x => decide (x.ref ≠ t.ref)).length + 1 = l.length := by
  intro l
  induction l with
  | nil => intro _ h; simp at h
  | cons x xs ih =>
    intro nodup hm
    rw [List.map_cons, List.nodup_cons] at nodup
    by_cases hx : x.ref = t.ref
    · have hxt : x = t := by
        rcases List.mem_cons.1 hm with rfl | hm
        · rfl
        · exact absurd (List.mem_map.2 ⟨t, hm, hx.symm⟩) nodup.1
      subst hxt
      have hall : xs.filter (fun y => decide (y.ref ≠ x.ref)) = xs := by
        apply List.filter_eq_self.2
        intro y hy
        have : y.ref ≠ x.ref := fun h => nodup.1 (List.mem_map.2 ⟨y, hy, h⟩)
        simpa using this
      rw [List.filter_cons_of_neg (by simp), hall]
      simp
    · have hm' : t ∈ xs := by
        rcases List.mem_cons.1 hm with rfl | hm
        · exact absurd rfl hx
        · exact hm
      have := ih nodup.2 hm'
      rw [List.filter_cons_of_pos (by simpa using hx)]
      simp only [List.length_cons]
      omega

theorem remove_length (b : Board) (g : Good b) (r : TipId) (t : Tip) (h : b.get r = some t) :
    (b.remove r).tips.length + 1 = b.tips.length := by
  obtain ⟨hm, hr⟩ := get_some h
  subst hr
  exact filter_remove_length t b.tips g.1 hm

theorem fresh_ref_range (n : Nat) (outs : List Out) (t : Tip) (h : t ∈ Board.fresh n outs) :
    n ≤ t.ref ∧ t.ref < n + outs.length := by
  have : t.ref ∈ (Board.fresh n outs).map (·.ref) := List.mem_map.2 ⟨t, h, rfl⟩
  rw [fresh_refs, List.mem_range'_1] at this
  exact this

theorem good_post (p : Params) (ev : Evidence) (b b' : Board) (outs : List Out) (d : Nat)
    (g : Good b) (h : stepFn p ev b (.post outs d) = .ok b') : Good b' := by
  obtain ⟨_, _, rfl⟩ := (post_ok_iff p ev b b' outs d).1 h
  obtain ⟨he, hn⟩ := addAll_tips b outs
  refine ⟨?_, ?_⟩
  · rw [he, List.map_append]
    refine List.nodup_append.2 ⟨g.1, ?_, ?_⟩
    · rw [fresh_refs]; exact List.nodup_range'
    · intro a ha c hc heq
      rw [fresh_refs, List.mem_range'_1] at hc
      obtain ⟨x, hx, hxa⟩ := List.mem_map.1 ha
      have h1 := g.2 x hx
      have h2 := hc.1
      have h3 : x.ref = a := hxa
      have h4 : c < b.next := by rw [← heq, ← h3]; exact h1
      exact absurd h4 (Nat.not_lt.2 h2)
  · intro t hm
    rw [he, List.mem_append] at hm
    rw [hn]
    rcases hm with hm | hm
    · exact Nat.lt_of_lt_of_le (g.2 t hm) (Nat.le_add_right _ _)
    · exact (fresh_ref_range b.next outs t hm).2

theorem setContent_refs (b : Board) (r : TipId) (c : String) :
    (b.setContent r c).tips.map (·.ref) = b.tips.map (·.ref) := by
  unfold Board.setContent
  simp only [List.map_map]
  apply List.map_congr_left
  intro t _
  by_cases h : t.ref = r <;> simp [h]

theorem setHolder_refs (b : Board) (r : TipId) (h : Holder) :
    (b.setHolder r h).tips.map (·.ref) = b.tips.map (·.ref) := by
  unfold Board.setHolder
  simp only [List.map_map]
  apply List.map_congr_left
  intro t _
  by_cases h : t.ref = r <;> simp [h]

theorem good_edit (p : Params) (ev : Evidence) (b b' : Board) (r : TipId) (c : String)
    (g : Good b) (h : stepFn p ev b (.edit r c) = .ok b') : Good b' := by
  obtain ⟨t, hg, hu, rfl⟩ := (edit_ok_iff p ev b b' r c).1 h
  refine ⟨?_, ?_⟩
  · rw [setContent_refs]; exact g.1
  · intro x hx
    unfold Board.setContent at hx ⊢
    obtain ⟨y, hy, hxy⟩ := List.mem_map.1 hx
    have hlt := g.2 y hy
    by_cases hr : y.ref = r
    · rw [if_pos hr] at hxy; subst hxy; exact hlt
    · rw [if_neg hr] at hxy; subst hxy; exact hlt

theorem good_handOver (p : Params) (ev : Evidence) (b b' : Board) (r : TipId) (hh : Holder)
    (g : Good b) (h : stepFn p ev b (.handOver r hh) = .ok b') : Good b' := by
  obtain ⟨t, hg, hu, rfl⟩ := (handOver_ok_iff p ev b b' r hh).1 h
  refine ⟨?_, ?_⟩
  · rw [setHolder_refs]; exact g.1
  · intro x hx
    unfold Board.setHolder at hx ⊢
    obtain ⟨y, hy, hxy⟩ := List.mem_map.1 hx
    have hlt := g.2 y hy
    by_cases hr : y.ref = r
    · rw [if_pos hr] at hxy; subst hxy; exact hlt
    · rw [if_neg hr] at hxy; subst hxy; exact hlt

theorem good_burn (p : Params) (ev : Evidence) (b b' : Board) (r : TipId) (d : Nat)
    (g : Good b) (h : stepFn p ev b (.burn r d) = .ok b') : Good b' := by
  obtain ⟨t, hg, hu, rfl⟩ := (burn_ok_iff p ev b b' r d).1 h
  unfold Board.remove
  refine ⟨?_, ?_⟩
  · exact (List.Sublist.map _ List.filter_sublist).nodup g.1
  · intro x hx
    exact g.2 x ((List.mem_filter.1 hx).1)

theorem good_step (p : Params) (ev : Evidence) (b b' : Board) (a : Action)
    (g : Good b) (h : stepFn p ev b a = .ok b') : Good b' := by
  cases a with
  | post outs d => exact good_post p ev b b' outs d g h
  | edit r c => exact good_edit p ev b b' r c g h
  | handOver r hh => exact good_handOver p ev b b' r hh g h
  | burn r d => exact good_burn p ev b b' r d g h

theorem reach_good (p : Params) (b : Board) (h : Reach p b) : Good b := by
  induction h with
  | start => exact ⟨by simp [Board.empty], by simp [Board.empty]⟩
  | step b b' ev a _ hs ih => exact good_step p ev b b' a ih hs

theorem mem_setContent {b : Board} {r : TipId} {c : String} {x : Tip}
    (h : x ∈ (b.setContent r c).tips) :
    (x ∈ b.tips ∧ x.ref ≠ r) ∨ ∃ y ∈ b.tips, y.ref = r ∧ x = { y with content := c } := by
  unfold Board.setContent at h
  obtain ⟨y, hy, hxy⟩ := List.mem_map.1 h
  by_cases hr : y.ref = r
  · right
    refine ⟨y, hy, hr, ?_⟩
    rw [if_pos hr] at hxy
    exact hxy.symm
  · left
    rw [if_neg hr] at hxy
    subst hxy
    exact ⟨hy, hr⟩

theorem mem_setHolder {b : Board} {r : TipId} {hh : Holder} {x : Tip}
    (h : x ∈ (b.setHolder r hh).tips) :
    (x ∈ b.tips ∧ x.ref ≠ r) ∨ ∃ y ∈ b.tips, y.ref = r ∧ x = { y with holder := hh } := by
  unfold Board.setHolder at h
  obtain ⟨y, hy, hxy⟩ := List.mem_map.1 h
  by_cases hr : y.ref = r
  · right
    refine ⟨y, hy, hr, ?_⟩
    rw [if_pos hr] at hxy
    exact hxy.symm
  · left
    rw [if_neg hr] at hxy
    subst hxy
    exact ⟨hy, hr⟩

theorem frame (p : Params) (ev : Evidence) (b b' : Board) (a : Action)
    (h : stepFn p ev b a = .ok b') (t : Tip) (other : t.ref ∉ touched b a) :
    t ∈ b'.tips ↔ t ∈ b.tips := by
  cases a with
  | post outs d =>
    obtain ⟨_, _, rfl⟩ := (post_ok_iff p ev b b' outs d).1 h
    rw [(addAll_tips b outs).1, List.mem_append]
    constructor
    · intro hm
      rcases hm with hm | hm
      · exact hm
      · exact absurd (List.mem_map.2 ⟨t, hm, rfl⟩) other
    · exact Or.inl
  | edit r c =>
    obtain ⟨t0, hg, hu, rfl⟩ := (edit_ok_iff p ev b b' r c).1 h
    have hne : t.ref ≠ r := fun hr => other (by simp [touched, hr])
    constructor
    · intro hm
      rcases mem_setContent hm with ⟨hx, _⟩ | ⟨y, hy, hyr, rfl⟩
      · exact hx
      · exact absurd hyr.symm (fun h => hne (by simpa using h.symm))
    · intro hm
      unfold Board.setContent
      exact List.mem_map.2 ⟨t, hm, by simp [hne]⟩
  | handOver r hh =>
    obtain ⟨t0, hg, hu, rfl⟩ := (handOver_ok_iff p ev b b' r hh).1 h
    have hne : t.ref ≠ r := fun hr => other (by simp [touched, hr])
    constructor
    · intro hm
      rcases mem_setHolder hm with ⟨hx, _⟩ | ⟨y, hy, hyr, rfl⟩
      · exact hx
      · exact absurd hyr.symm (fun h => hne (by simpa using h.symm))
    · intro hm
      unfold Board.setHolder
      exact List.mem_map.2 ⟨t, hm, by simp [hne]⟩
  | burn r d =>
    obtain ⟨t0, hg, hu, rfl⟩ := (burn_ok_iff p ev b b' r d).1 h
    have hne : t.ref ≠ r := fun hr => other (by simp [touched, hr])
    unfold Board.remove
    constructor
    · intro hm; exact (List.mem_filter.1 hm).1
    · intro hm; exact List.mem_filter.2 ⟨hm, by simpa using hne⟩

theorem edit_refused (p : Params) (ev : Evidence) (b : Board) (r : TipId) (c : String)
    (t : Tip) (present : b.get r = some t) (unauthorized : ev.authorizes t.holder = false) :
    stepFn p ev b (.edit r c) = .error .holderDidNotAuthorize := by
  simp [stepFn, present, holderRefusal, unauthorized]

theorem handOver_refused (p : Params) (ev : Evidence) (b : Board) (r : TipId) (h : Holder)
    (t : Tip) (present : b.get r = some t) (unauthorized : ev.authorizes t.holder = false) :
    stepFn p ev b (.handOver r h) = .error .holderDidNotAuthorize := by
  simp [stepFn, present, holderRefusal, unauthorized]

theorem burn_refused (p : Params) (ev : Evidence) (b : Board) (r : TipId) (d : Nat)
    (t : Tip) (present : b.get r = some t) (unauthorized : ev.authorizes t.holder = false) :
    stepFn p ev b (.burn r d) = .error .holderDidNotAuthorize := by
  simp [stepFn, present, holderRefusal, unauthorized]

theorem get_setContent (b : Board) (r : TipId) (c : String) (t : Tip) (h : b.get r = some t) :
    (b.setContent r c).get r = some { t with content := c } := by
  obtain ⟨_, her⟩ := get_some h
  unfold Board.get Board.setContent at *
  simp only [List.find?_map]
  have hf : ((fun x : Tip => x.ref == r) ∘
      fun t : Tip => if t.ref = r then { t with content := c } else t) = fun x => x.ref == r := by
    funext x
    by_cases hx : x.ref = r <;> simp [hx]
  rw [hf, h]
  simp [her]

theorem get_setHolder (b : Board) (r : TipId) (hh : Holder) (t : Tip) (h : b.get r = some t) :
    (b.setHolder r hh).get r = some { t with holder := hh } := by
  obtain ⟨_, her⟩ := get_some h
  unfold Board.get Board.setHolder at *
  simp only [List.find?_map]
  have hf : ((fun x : Tip => x.ref == r) ∘
      fun t : Tip => if t.ref = r then { t with holder := hh } else t) = fun x => x.ref == r := by
    funext x
    by_cases hx : x.ref = r <;> simp [hx]
  rw [hf, h]
  simp [her]

/-- A parameter record for the examples: a fee of one million lovelace. -/
def exampleParams : Params := ⟨1000000⟩

namespace Examples

def pOn : Params := exampleParams

def oGood : Out := ⟨"alice", "EAAA", "content"⟩

def t0 : Tip := ⟨0, "alice", "EAAA", "content"⟩

def ev0 : Evidence := Evidence.ofHolders ["alice"]

def evNone : Evidence := Evidence.ofHolders []

def b0 : Board := Board.empty

def b1 : Board := ⟨[t0], 1⟩

theorem reach_b0 (p : Params) : Reach p b0 := Reach.start

theorem reach_b1 : Reach pOn b1 :=
  Reach.step b0 b1 ev0 (.post [oGood] 1000000) (reach_b0 pOn) (by rfl)

end Examples

end TipBoard
