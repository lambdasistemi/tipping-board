import TipBoard.Support
import TipBoard.Policy
import Lean
import Std.Data.HashMap

/-! The tip board corpus driver. It executes the model's `stepFn` on a grid of boards, steps and
evidence under each fee, and on every step of every story file, and prints the results as JSON.
Expected outcomes written in a story file are never read here: every cell is computed. The
tables of parameters, evidence and boards are shared by the cells that name them. -/
open Lean TipBoard

namespace TipBoardDriver

def jStr (s : String) : Json := Json.str s
def jNat (n : Nat) : Json := toJson n

def outJson (o : Out) : Json :=
  Json.mkObj [("holder", jStr o.holder), ("name", jStr o.name), ("content", jStr o.content)]

def tipJson (t : Tip) : Json :=
  Json.mkObj [("ref", jNat t.ref), ("holder", jStr t.holder), ("name", jStr t.name),
    ("content", jStr t.content)]

def boardJson (b : Board) : Json :=
  Json.mkObj [("tips", toJson (b.tips.map tipJson)), ("next", jNat b.next)]

def actionJson : Action → Json
  | .post outs d => Json.mkObj [("kind", "post"), ("outs", toJson (outs.map outJson)),
      ("donation", jNat d)]
  | .edit r c => Json.mkObj [("kind", "edit"), ("ref", jNat r), ("content", jStr c)]
  | .handOver r h => Json.mkObj [("kind", "handOver"), ("ref", jNat r), ("holder", jStr h)]
  | .burn r d => Json.mkObj [("kind", "burn"), ("ref", jNat r), ("donation", jNat d)]

structure Switches where
  fee : Nat
  deriving DecidableEq

def Switches.params (s : Switches) : Params := ⟨s.fee⟩
def switchesJson (s : Switches) : Json := Json.mkObj [("fee", jNat s.fee)]

structure Tables where
  holders : List String := []
  deriving DecidableEq

def Tables.evidence (t : Tables) : Evidence := Evidence.ofHolders t.holders
def Tables.append (a b : Tables) : Tables := ⟨a.holders ++ b.holders⟩
def tablesJson (t : Tables) : Json := Json.mkObj [("authorizes", toJson t.holders)]

/-! ### Decoding the story files -/

def getS (j : Json) (k : String) : Except String String := j.getObjValAs? String k
def getN (j : Json) (k : String) : Except String Nat := j.getObjValAs? Nat k
def getL (j : Json) (k : String) : Except String (List Json) := do
  match ← j.getObjVal? k with
  | Json.arr xs => pure xs.toList
  | _ => throw s!"{k} is not a list"
def optL (j : Json) (k : String) : List Json :=
  match j.getObjVal? k with
  | .ok (Json.arr xs) => xs.toList
  | _ => []

def parseOut (j : Json) : Except String Out := do
  pure ⟨← getS j "holder", ← getS j "name", ← getS j "content"⟩

def parseAction (j : Json) : Except String Action := do
  match ← getS j "kind" with
  | "post" => pure (.post (← (← getL j "outs").mapM parseOut) (← getN j "donation"))
  | "edit" => pure (.edit (← getN j "ref") (← getS j "content"))
  | "handOver" => pure (.handOver (← getN j "ref") (← getS j "holder"))
  | "burn" => pure (.burn (← getN j "ref") (← getN j "donation"))
  | other => throw s!"unknown move kind {other}"

def parseTables (j : Json) : Except String Tables := do
  pure ⟨← (optL j "authorizes").mapM fun x => x.getStr?⟩

def parseSwitches (j : Json) : Except String Switches := do pure ⟨← getN j "fee"⟩

/-! ### Cells and the shared tables -/

structure Cell where
  label : String
  switches : Switches
  evidence : Tables
  board : Board
  action : Action
  result : Except Refusal Board

def runCell (label : String) (s : Switches) (e : Tables) (b : Board) (a : Action) : Cell :=
  ⟨label, s, e, b, a, stepFn s.params e.evidence b a⟩

structure Index where
  switches : Array Json := #[]
  switchKeys : Std.HashMap String Nat := {}
  evidences : Array Json := #[]
  evidenceKeys : Std.HashMap String Nat := {}
  boards : Array Json := #[]
  boardKeys : Std.HashMap String Nat := {}

def intern (arr : Array Json) (keys : Std.HashMap String Nat) (j : Json) :
    Array Json × Std.HashMap String Nat × Nat :=
  let k := j.compress
  match keys[k]? with
  | some i => (arr, keys, i)
  | none => (arr.push j, keys.insert k arr.size, arr.size)

def Index.switch (ix : Index) (s : Switches) : Index × Nat :=
  let (a, k, i) := intern ix.switches ix.switchKeys (switchesJson s)
  ({ ix with switches := a, switchKeys := k }, i)

def Index.evidence (ix : Index) (t : Tables) : Index × Nat :=
  let (a, k, i) := intern ix.evidences ix.evidenceKeys (tablesJson t)
  ({ ix with evidences := a, evidenceKeys := k }, i)

def Index.board (ix : Index) (b : Board) : Index × Nat :=
  let (a, k, i) := intern ix.boards ix.boardKeys (boardJson b)
  ({ ix with boards := a, boardKeys := k }, i)

def Index.cell (ix : Index) (c : Cell) (withLabel : Bool) : Index × Json :=
  let (ix, p) := ix.switch c.switches
  let (ix, e) := ix.evidence c.evidence
  let (ix, b) := ix.board c.board
  let (ix, r) := match c.result with
    | .ok b' => let (ix, i) := ix.board b'; (ix, Json.mkObj [("ok", jNat i)])
    | .error why => (ix, Json.mkObj [("error", jStr why.name)])
  let fields := [("p", jNat p), ("e", jNat e), ("b", jNat b), ("m", actionJson c.action), ("r", r)]
  (ix, Json.mkObj (if withLabel then ("label", jStr c.label) :: fields else fields))

def Cell.after (c : Cell) : Board :=
  match c.result with
  | .ok b' => b'
  | .error _ => c.board

/-! ### The real targets, holders and URLs of the grid -/

def root : String := "EINmHd5g7iV-UldkkkKyBIH052bIyxZNBn9pq-zNrYoS"
def delegator : String := "EDP1vHcw_wc4M__Fj53-cJaBnZZASd-aMTaSyWEQ-PC2"
def cfIssuer : String := "EGpdFYdBkhbMBqTkUGaYeHmu0cX0EgxohGXwY6uLa2d2"
def cfWallet : String := "EFMPf5HdMA3Wd09_Rq3hNjgRFw1XKhHeuIW6Noqhszd3"
def witnessAid : String := "BBilc4-L3tFUnfM_wJr4S4OJanAv_VmF_dJNN6vkf2Ha"

def rootWallet : Holder := "c04b24390f39b6ca846a7745d8997e848640abb1105d86340c698469"
def issuerWallet : Holder := "abe5dff8e38d51688a1c9783fa48da28f4b457d2f080f7f7ebffd68f"
def benefactorWallet : Holder := "5aeca8699ad8217583f25a0c4c77b5668412ef064f5ce43368058f3a"
def otherWallet : Holder := "e356472f3c78b4bd1170ccb51984fb7ae2e7e096aa44336ba2ed755a"

def rootUrl : String := "http://65.21.253.212:5623/oobi/" ++ root ++ "/controller"
def rootWitnessUrl : String := "http://102.37.159.99:5623/oobi/" ++ root ++ "/witness"
def cfAgentUrl : String := "https://keria.dev.idw-sandboxes.cf-deployments.org/oobi/" ++ cfIssuer
def witnessUrl : String := "http://witnesses:5642/oobi/" ++ witnessAid ++ "/controller"

def dateA : String := "2026-12-11T10:00:00.000000+00:00"
def dateLater : String := "2026-12-11T10:00:01.000000+00:00"

/-- The content of an OOBI tip: the target, a URL and a date, as one text the board never reads. -/
def oobiContent (target url date : String) : String :=
  (Json.mkObj [("target", jStr target), ("url", jStr url), ("date", jStr date)]).compress

/-- A stand-in for the full hash of a target as an asset name (the model leaves the hash opaque). -/
def assetOf (target : String) : AssetName := "hash-of-" ++ target

def tip (holder target url date : String) : Out :=
  ⟨holder, assetOf target, oobiContent target url date⟩

def evidenceFor (b : Board) (mode : Nat) (a : Action) : Tables :=
  if mode = 1 then {} else
  if mode = 2 then { holders := [otherWallet] } else
  match a with
  | .post outs _ => { holders := outs.map (·.holder) }
  | .edit r _ | .handOver r _ | .burn r _ =>
      match b.get r with
      | some t => { holders := [t.holder] }
      | none => {}

def postMoves (s : Switches) : List (String × Action) :=
  let own := tip rootWallet root rootUrl dateA
  let other := tip issuerWallet cfIssuer cfAgentUrl dateA
  let third := tip benefactorWallet witnessAid witnessUrl dateA
  [("a controller posts a tip about its own identifier, paying the fee", .post [own] s.fee),
   ("a benefactor posts a tip about another identifier", .post [tip benefactorWallet root rootWitnessUrl dateA] s.fee),
   ("three tips in one transaction, donating three fees", .post [own, other, third] (3 * s.fee)),
   ("three tips donating two fees", .post [own, other, third] (2 * s.fee)),
   ("a tip donating nothing", .post [own] 0),
   ("a tip donating one lovelace short of the fee", .post [own] (s.fee - 1)),
   ("a tip donating more than the fee", .post [own] (s.fee + 7)),
   ("a post of nothing", .post [] s.fee),
   ("a tip whose content is a malformed date", .post [tip rootWallet root rootUrl "2026-12-11 10:00:00"] s.fee),
   ("a tip whose content is free text", .post [⟨rootWallet, assetOf root, "free text"⟩] s.fee),
   ("a tip whose asset name is not the hash of its target", .post [⟨rootWallet, assetOf delegator, oobiContent root rootUrl dateA⟩] s.fee),
   ("a tip held by a wallet other than the poster", .post [tip otherWallet root rootUrl dateA] s.fee),
   ("a witness is listed with an ordinary tip", .post [third] s.fee),
   ("the same asset name posted again", .post [own] s.fee)]

def holderMoves (r : Nat) : List (String × Action) :=
  let tag := s!" (tip {r})"
  [("the holder edits the content" ++ tag, .edit r (oobiContent root rootWitnessUrl dateLater)),
   ("an edit to free text" ++ tag, .edit r "free text"),
   ("the holder hands the tip to another wallet" ++ tag, .handOver r otherWallet),
   ("the holder hands the tip to itself" ++ tag, .handOver r rootWallet),
   ("the holder burns the tip" ++ tag, .burn r 0),
   ("a burn with a donation" ++ tag, .burn r 1000000)]

def movesFor (s : Switches) : List (String × Action) :=
  postMoves s ++ holderMoves 0 ++ holderMoves 1 ++
    [("an edit of a tip that is not there", .edit 9 "x"),
     ("a hand-over of a tip that is not there", .handOver 9 otherWallet),
     ("a burn of a tip that is not there", .burn 9 0)]

def runAll (s : Switches) (b : Board) (steps : List Action) : Except String Board :=
  steps.foldlM (fun b a => do
    let c := runCell "setup" s (evidenceFor b 0 a) b a
    match c.result with
    | .ok b' => pure b'
    | .error why => throw s!"setup step refused: {why.name}") b

def gridBoards (s : Switches) : Except String (List (String × Board)) := do
  let own := tip rootWallet root rootUrl dateA
  let b1 ← runAll s Board.empty [.post [own] s.fee]
  let b2 ← runAll s Board.empty [.post [own, tip benefactorWallet root rootWitnessUrl dateA] (2 * s.fee)]
  pure [("an empty board", Board.empty), ("one tip", b1), ("two tips under one asset name", b2)]

def gridSwitches : List Switches := [⟨1000000⟩, ⟨0⟩, ⟨2500000⟩]

def modeName (m : Nat) : String :=
  match m with
  | 0 => "the holder authorizes"
  | 1 => "nobody authorizes"
  | _ => "another wallet only"

def relevant (b : Board) : Action → Bool
  | .edit r _ | .handOver r _ | .burn r _ => !b.tips.isEmpty || r = 9
  | _ => true

def gridCells : Except String (List Cell) := do
  let mut cells : List Cell := []
  for s in gridSwitches do
    let boards ← gridBoards s
    for (bname, b) in boards do
      for (mname, a) in (movesFor s).filter (fun (_, a) => relevant b a) do
        for mode in [0, 1, 2] do
          let label := s!"fee {s.fee}; {bname}; {mname}; {modeName mode}"
          cells := cells ++ [runCell label s (evidenceFor b mode a) b a]
  pure cells

/-! ### The stories -/

def storyCells (s : Switches) (start : Tables)
    (steps : List (String × Tables × Action)) (board : Board) : List Cell × Board :=
  steps.foldl (fun (acc : List Cell × Board) (note, extra, a) =>
    let c := runCell note s (start.append extra) acc.2 a
    (acc.1 ++ [c], c.after)) ([], board)

def parseSteps (xs : List Json) : Except String (List (String × Tables × Action)) :=
  xs.mapM fun x => do
    let note := (x.getObjValAs? String "note").toOption.getD ""
    let extra ← match x.getObjVal? "evidence" with
      | .ok e => parseTables e
      | .error _ => pure {}
    pure (note, extra, ← parseAction (← x.getObjVal? "move"))

def story (ix0 : Index) (raw : Json) : Except String (Index × Json) := do
  let id ← getN raw "id"
  let slug ← getS raw "slug"
  let title ← getS raw "title"
  let goal ← getS raw "goal"
  let s ← parseSwitches (← raw.getObjVal? "switches")
  let start ← match raw.getObjVal? "evidence" with
    | .ok e => parseTables e
    | .error _ => pure {}
  let steps ← parseSteps (← getL raw "steps")
  let (cells, final) := storyCells s start steps Board.empty
  let mut ix := ix0
  let mut cellJson : List Json := []
  for c in cells do
    let (ix2, j) := ix.cell c false
    ix := ix2
    cellJson := cellJson ++ [j]
  let mut forks : List Json := []
  for f in ← getL raw "forks" do
    let at_ ← getN f "at"
    if at_ > steps.length then throw s!"story {id}: fork exceeds trunk"
    let (_, mid) := storyCells s start (steps.take at_) Board.empty
    let extra ← match f.getObjVal? "evidence" with
      | .ok e => parseTables e
      | .error _ => pure {}
    let fsteps ← parseSteps (← getL f "steps")
    let (fcells, ffinal) := storyCells s (start.append extra) fsteps mid
    let mut fj : List Json := []
    for c in fcells do
      let (ix', j) := ix.cell c false
      ix := ix'
      fj := fj ++ [j]
    let (ix', fi) := ix.board ffinal
    ix := ix'
    forks := forks ++ [Json.mkObj [("id", ← f.getObjVal? "id"), ("at", jNat at_), ("cells", toJson fj), ("final", jNat fi)]]
  let (ixF, fin) := ix.board final
  pure (ixF, Json.mkObj [("id", jNat id), ("slug", jStr slug), ("title", jStr title),
    ("goal", jStr goal), ("cells", toJson cellJson), ("final", jNat fin), ("forks", toJson forks)])

/-! ### The minting policy vectors -/

structure PolicyCase where
  label : String
  fee : Nat
  mint : Mint
  donation : Option Nat

def PolicyCase.accepted (c : PolicyCase) : Bool := policyAccepts c.fee c.mint c.donation

def entryJson (e : AssetName × Int) : Json :=
  Json.mkObj [("name", jStr e.1), ("quantity", toJson e.2)]

def policyCaseJson (c : PolicyCase) : Json :=
  Json.mkObj [("label", jStr c.label), ("fee", jNat c.fee), ("mint", toJson (c.mint.map entryJson)),
    ("donation", match c.donation with | none => Json.null | some d => jNat d),
    ("accepted", toJson c.accepted)]

def policyFee : Nat := 1000000

def thirtyTwoBytes : String := "abcdefghijklmnopqrstuvwxyz012345"

def policyStories : List PolicyCase :=
  let f := policyFee
  [⟨"post one tip", f, [("tip", 1)], some f⟩,
   ⟨"post one tip overpaying", f, [("tip", 1)], some (f + 7)⟩,
   ⟨"post one tip one lovelace short", f, [("tip", 1)], some (f - 1)⟩,
   ⟨"post one tip without a donation field", f, [("tip", 1)], none⟩,
   ⟨"post three tips paying two fees", f, [("a", 1), ("b", 1), ("c", 1)], some (2 * f)⟩,
   ⟨"post three tips paying three fees", f, [("a", 1), ("b", 1), ("c", 1)], some (3 * f)⟩,
   ⟨"post three tips under one name paying two fees", f, [("tip", 3)], some (2 * f)⟩,
   ⟨"post three tips under one name paying three fees", f, [("tip", 3)], some (3 * f)⟩,
   ⟨"burn one tip without a donation", f, [("tip", -1)], none⟩,
   ⟨"burn one tip with a donation", f, [("tip", -1)], some 5⟩,
   ⟨"burn two and post one paying the fee", f, [("old", -2), ("new", 1)], some f⟩,
   ⟨"burn two and post one one lovelace short", f, [("old", -2), ("new", 1)], some (f - 1)⟩,
   ⟨"a free tip board posts without a donation", 0, [("a", 1), ("b", 4)], none⟩,
   ⟨"a free tip board posts with a donation", 0, [("a", 1)], some 3⟩,
   ⟨"post under an empty name", f, [("", 1)], some f⟩,
   ⟨"post under a short name", f, [("t", 1)], some f⟩,
   ⟨"post under a name of thirty-two bytes", f, [(thirtyTwoBytes, 1)], some f⟩,
   ⟨"post under an empty name one lovelace short", f, [("", 1)], some (f - 1)⟩]

def policyFees : List Nat := [0, 1, 1000000, 2500000]

def policyShapes : List (List Int) :=
  [[1], [2], [3], [10], [-1], [-3], [1, 1], [1, 1, 1], [2, 1], [1, -1], [2, -3], [3, -2], [-1, -1],
   [5, 1, -4]]

def namedMint (quantities : List Int) : Mint :=
  (quantities.zipIdx).map fun (q, i) => (s!"name{i}", q)

def policyDonations (fee units : Nat) : List (Option Nat) :=
  let exact := fee * units
  let candidates : List (Option Nat) :=
    [none, some 0, some (exact - 1), some exact, some (exact + 1), some (exact + 7)]
  candidates.foldl (fun acc c => if acc.contains c then acc else acc ++ [c]) []

def policyGrid : List PolicyCase :=
  policyFees.flatMap fun fee =>
    policyShapes.flatMap fun shape =>
      let mint := namedMint shape
      (policyDonations fee (unitsMinted mint)).map fun donation =>
        ⟨s!"fee {fee}; quantities {shape}; donation {repr donation}", fee, mint, donation⟩

def policyVectors : Json :=
  Json.mkObj [("schema", toJson "tip-board.policy-vectors"), ("version", toJson (1 : Nat)),
    ("stories", toJson (policyStories.map policyCaseJson)),
    ("grid", toJson (policyGrid.map policyCaseJson))]

end TipBoardDriver

open TipBoardDriver in
def main (args : List String) : IO Unit := do
  if args.headD "" == "policy-vectors" then
    IO.println policyVectors.compress
    return
  let directory : System.FilePath := args.headD "../simulator/tip-board-scenarios"
  let entries ← directory.readDir
  let names := (entries.toList.map (fun entry => entry.fileName)).filter (·.endsWith ".json")
  let names := names.mergeSort (· ≤ ·)
  let mut ix : Index := {}
  let mut storiesJson : List Json := []
  for name in names do
    let text ← IO.FS.readFile (directory / name)
    match (Json.parse text >>= fun raw => story ix raw) with
    | .error reason => throw (IO.userError s!"{name}: {reason}")
    | .ok (ix', value) =>
        ix := ix'
        storiesJson := storiesJson ++ [value]
  let cells ← match gridCells with
    | .ok cs => pure cs
    | .error reason => throw (IO.userError s!"grid: {reason}")
  let mut gridJson : List Json := []
  for c in cells do
    let (ix', j) := ix.cell c true
    ix := ix'
    gridJson := gridJson ++ [j]
  IO.println (Json.mkObj [("schema", toJson "tip-board.corpus"),
    ("version", toJson (1 : Nat)),
    ("switches", toJson ix.switches), ("evidences", toJson ix.evidences),
    ("boards", toJson ix.boards),
    ("grid", toJson gridJson), ("stories", toJson storiesJson)]).compress
