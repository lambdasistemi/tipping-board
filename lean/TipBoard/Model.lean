import Lean.Data.Json

/-! The tip board: tips about identifiers, held on chain as outputs in their holders' own wallets
(requirements R1 to R5 and the invariants of `specs/001-tip-board/spec.md`, issue 1).

A tip is one output holding one tip asset, with an opaque content as its inline datum. The tip
asset's name is meant as the full hash of the target identifier, and the content of an OOBI tip
carries a target, a URL and a date; the model treats the asset name and the content as opaque
texts that the tip board stores and never judges. Tips are told apart by their own identity
(`TipId`), never by asset name: several tips may share one. A tip lives in its holder's wallet;
there is no holding script, no deposit, no writer key in the datum and no refund.

Four steps move the board. A post creates one or many tips, all or none, when the transaction's
treasury donation is at least the fee for each tip asset it mints (R1). An edit replaces the
content of one tip, a hand-over replaces its holder, and a burn removes it; each is the holder's
act, authorized by the ledger's spending rule, which the model takes as an evidence flag (R2).
Every refusal has a name (R4). A step names the tips it touches and no others (R3). After a
hand-over control follows the asset: the new holder is the only one who authorizes.

The only parameter is the fee, fixed at deployment (R5): any natural number of lovelace, with no
condition. The fee is charged for each tip asset a post mints, and a donation above it is
accepted (the question whether the fee is per asset or per transaction, and at least or exactly,
is open with the operator; the model applies per asset, at least).

What the model does not state: bytes (CBOR datums, asset-name encoding, the hash function and
signatures: the holder's authorization is a decidable flag in `Evidence`, never restated);
minimum ADA and transaction fees (a tip's value is its output's own, which a burn leaves with the
holder); the output reference of a recreated output (the model keeps the identity of the tip
across an edit and a hand-over); what the content means and what a URL serves, and how a hunter discovers, reads and ranks
tips (all outside the model); whether the content names the identifier
whose hash is the asset name. -/
open Lean

namespace TipBoard

/-- A wallet, as text: the holder of a tip. -/
abbrev Holder := String

/-- The name of a tip asset, as text: meant as the full hash of the target, never read. -/
abbrev AssetName := String

/-- The identity of a tip: allocated once when it is posted, kept through its edits and
hand-overs, and never given again after it is burned. -/
abbrev TipId := Nat

/-- The refusals (R4), in the order their guards are checked. -/
inductive Refusal where
  | nothingToPost
  | donationBelowFee
  | noSuchTip
  | holderDidNotAuthorize
  deriving DecidableEq, Repr

/-- The text of a refusal name. -/
def Refusal.name : Refusal → String
  | .nothingToPost => "nothing to post"
  | .donationBelowFee => "the treasury donation is below the fee for the tips posted"
  | .noSuchTip => "no such tip"
  | .holderDidNotAuthorize => "the holder did not authorize"

/-- The parameter of the model (R5): the posting fee in lovelace, fixed at deployment. -/
structure Params where
  fee : Nat

/-- One tip: its identity, its holder, its tip asset's name and its opaque content. -/
structure Tip where
  ref : TipId
  holder : Holder
  name : AssetName
  content : String
  deriving DecidableEq, Repr, ToJson, FromJson

/-- The tip board: its live tips and the next identity to give. -/
structure Board where
  tips : List Tip
  next : Nat
  deriving DecidableEq, Repr

/-- The empty board. -/
def Board.empty : Board := ⟨[], 0⟩

/-- The tip of an identity, if live. -/
def Board.get (b : Board) (r : TipId) : Option Tip :=
  b.tips.find? (fun t => t.ref == r)

/-- One output a post creates, holding one freshly minted tip asset: its holder, the asset's name
and the content of its datum. -/
structure Out where
  holder : Holder
  name : AssetName
  content : String
  deriving DecidableEq, Repr

/-- The tips a post of outputs creates when the next identity is `n`: one per output, in order,
under consecutive identities. -/
def Board.fresh (n : Nat) : List Out → List Tip
  | [] => []
  | o :: os => ⟨n, o.holder, o.name, o.content⟩ :: Board.fresh (n + 1) os

/-- The board with one tip added under the next identity. -/
def Board.add (b : Board) (o : Out) : Board :=
  ⟨b.tips ++ [⟨b.next, o.holder, o.name, o.content⟩], b.next + 1⟩

/-- The board with every output of a post added, in order. -/
def Board.addAll (b : Board) : List Out → Board
  | [] => b
  | o :: os => (b.add o).addAll os

/-- The board with the content of one tip replaced. -/
def Board.setContent (b : Board) (r : TipId) (c : String) : Board :=
  ⟨b.tips.map fun t => if t.ref = r then { t with content := c } else t, b.next⟩

/-- The board with the holder of one tip replaced. -/
def Board.setHolder (b : Board) (r : TipId) (h : Holder) : Board :=
  ⟨b.tips.map fun t => if t.ref = r then { t with holder := h } else t, b.next⟩

/-- The board without one tip. -/
def Board.remove (b : Board) (r : TipId) : Board :=
  ⟨b.tips.filter fun t => t.ref ≠ r, b.next⟩

/-- The board's moves. A post mints one tip asset per output and carries the transaction's
treasury donation; an edit sets a content; a hand-over sets a holder; a burn removes a tip and
observes the donation the transaction happens to carry, which it never needs. -/
inductive Action where
  | post (outs : List Out) (donation : Nat)
  | edit (ref : TipId) (content : String)
  | handOver (ref : TipId) (holder : Holder)
  | burn (ref : TipId) (donation : Nat)
  deriving DecidableEq, Repr

/-- What the ledger verifies over bytes, taken as given and never restated: whether the
transaction is authorized by a wallet, that is, whether the spending rule holds for an output of
that wallet. -/
structure Evidence where
  authorizes : Holder → Bool

/-- The evidence of a finite table of authorizing wallets. -/
def Evidence.ofHolders (holders : List Holder) : Evidence :=
  ⟨fun h => decide (h ∈ holders)⟩

/-- The refusal of the holder check for a tip, if any (R2). -/
def holderRefusal (ev : Evidence) (t : Tip) : Option Refusal :=
  if ev.authorizes t.holder then none else some .holderDidNotAuthorize

/-- The functional step of the tip board: the next board or the named refusal. A step that names
tips changes those and no others (R3). Only the fee, the donation and the holder's authorization
decide (R1, R2): the asset name, the holder a post names and the content are never judged. -/
def stepFn (p : Params) (ev : Evidence) (b : Board) : Action → Except Refusal Board
  | .post outs donation =>
      if outs.isEmpty then .error .nothingToPost
      else if donation < p.fee * outs.length then .error .donationBelowFee
      else .ok (b.addAll outs)
  | .edit r c =>
      match b.get r with
      | none => .error .noSuchTip
      | some t =>
          match holderRefusal ev t with
          | some why => .error why
          | none => .ok (b.setContent r c)
  | .handOver r h =>
      match b.get r with
      | none => .error .noSuchTip
      | some t =>
          match holderRefusal ev t with
          | some why => .error why
          | none => .ok (b.setHolder r h)
  | .burn r _ =>
      match b.get r with
      | none => .error .noSuchTip
      | some t =>
          match holderRefusal ev t with
          | some why => .error why
          | none => .ok (b.remove r)

/-- The identities of the tips a step names: the new identities of a post, the tip an edit, a
hand-over or a burn is about (R3). -/
def touched (b : Board) : Action → List TipId
  | .post outs _ => (Board.fresh b.next outs).map (·.ref)
  | .edit r _ => [r]
  | .handOver r _ => [r]
  | .burn r _ => [r]

/-- The number of tip assets a step mints. -/
def assetsMinted : Action → Nat
  | .post outs _ => outs.length
  | _ => 0

/-- The number of tip assets a step burns. -/
def assetsBurned : Action → Nat
  | .burn _ _ => 1
  | _ => 0

/-- The refusal of a step, if it is refused. -/
def refusalOf {α : Type} : Except Refusal α → Option Refusal
  | .error why => some why
  | .ok _ => none

/-- Reachable boards: the empty board, and any board a step accepts from a reachable board, with
any evidence. The function is the machine. -/
inductive Reach (p : Params) : Board → Prop where
  | start : Reach p Board.empty
  | step (b b' : Board) (ev : Evidence) (a : Action) :
      Reach p b → stepFn p ev b a = .ok b' → Reach p b'

end TipBoard
