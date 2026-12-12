import TipBoard.Model

/-! The tip asset minting policy, as the tip board model sees it (`specs/002-tip-asset-policy`).

A transaction that mints or burns tip assets runs the policy once. The policy looks at two things
only: what the transaction mints under the policy, as asset names with signed quantities, and the
treasury donation field of the transaction, which may be absent. It accepts exactly when the
donation is at least the fee times the number of tip asset units minted. Units burned in the same
transaction neither pay nor offset anything, asset names are never read, and the fee is the policy's
only parameter.

What this module does not state: where minted units go and whether their outputs carry a datum,
how a reader counts outputs that bundle several units, the bytes of an asset name, and the cost of
running the compiled policy. -/
namespace TipBoard

/-- What a transaction mints under the policy: asset names with signed quantities. A positive
quantity mints units, a negative one burns them. -/
abbrev Mint := List (AssetName × Int)

/-- The units one quantity mints: its positive part. -/
def unitsOf (quantity : Int) : Nat := if 0 < quantity then quantity.toNat else 0

/-- The tip asset units a mint creates: the sum of its positive quantities. -/
def unitsMinted (mint : Mint) : Nat := (mint.map fun entry => unitsOf entry.2).sum

/-- The verdict of the policy for a fee, a mint and the transaction's treasury donation, if it has
one: accepted exactly when the donation, taken as nothing when absent, is at least the fee times
the units minted. -/
def policyAccepts (fee : Nat) (mint : Mint) (donation : Option Nat) : Bool :=
  decide (fee * unitsMinted mint ≤ donation.getD 0)

/-- The mint of a post: one unit of each output's asset name. -/
def postMint (outs : List Out) : Mint := outs.map fun o => (o.name, 1)

/-- The mint of a burn of one tip: one unit of its asset name taken away, nothing if the tip is not
live. -/
def burnMint (b : Board) (r : TipId) : Mint :=
  match b.get r with
  | some t => [(t.name, -1)]
  | none => []

/-- A mint with one more unit of an asset name: the quantity of its entry goes up by one, or the
name gets an entry of one unit at the end. -/
def addUnit (name : AssetName) : Mint → Mint
  | [] => [(name, 1)]
  | entry :: rest =>
      if entry.1 = name then (entry.1, entry.2 + 1) :: rest else entry :: addUnit name rest

/-- The mint of a post as the ledger presents it: a map by asset name, with the quantity of each
name the number of outputs that mint a unit of it, so that three tips under one name are one entry
of quantity three. -/
def ledgerPostMint (outs : List Out) : Mint :=
  outs.foldl (fun mint o => addUnit o.name mint) []

end TipBoard
