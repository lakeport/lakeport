import LakeportWeb.Entry2.Root
import LakeportWeb.Session2.App
import Lakeport.Producer.AppAdapter
import LakeportDataCodec.Payload

/-!
Interactive keyed-reorder application root on the real `LakeportWeb.Entry2.Root` /
`Session2` / `CompleteDiff` / `FastPlacement` pipeline.

Used for fresh compiled Lean Wasm relinking and real headless Chromium verification of:
- LIS head-to-tail (1 `.place` op) vs tail-to-head vs reverse keyed reordering
- Focused first item (the item moved by LIS head-to-tail) AND focused stationary sibling
  focus, selection range, scroll offset, and live IME composition/draft behavior
- Zero physical `<input>` value overwrites on kept inputs when their model value is unchanged
- Explicit forced value write when a row's model value intentionally changes
-/

namespace KeyedReorderRoot

open Lakeport Lakeport.Signals Lakeport.Web Lakeport.Web.Entry2 ViewApi
open Lakeport.DataCodec (Bytes)

abbrev Meta := Producer.AppAdapter.Metadata
abbrev Refusal := Producer.Refusal
abbrev CommandError := Producer.CommandBytes.EncodeError
abbrev InboundError := Session2.App.InboundError

inductive Action where
  | headToTail
  | tailToHead
  | reverse
  | bumpTick
  | forceRow1
  deriving Repr, DecidableEq

structure State where
  order : List Nat
  values : List (Nat × String)
  ticks : Nat
  commits : Nat
  deriving Repr, DecidableEq

def initialState : State :=
  { order := [1, 2, 3, 4, 5]
    values := [(1, "alpha"), (2, "beta"), (3, "gamma"), (4, "delta"), (5, "epsilon")]
    ticks := 0
    commits := 0 }

def lookupValue (vals : List (Nat × String)) (k : Nat) : String :=
  match vals.find? (fun p => p.1 == k) with
  | some (_, v) => v
  | none => ""

def updateValue (vals : List (Nat × String)) (k : Nat) (v : String) : List (Nat × String) :=
  match vals with
  | [] => [(k, v)]
  | (k', v') :: rest =>
    if k' == k then (k, v) :: rest
    else (k', v') :: updateValue rest k v

def rotateHeadToTail : List Nat → List Nat
  | [] => []
  | x :: xs => xs ++ [x]

def rotateTailToHead (xs : List Nat) : List Nat :=
  match xs.reverse with
  | [] => []
  | last :: revInit => last :: revInit.reverse

def mkButton (action : Action) (attrName text : String) : View Action Nat :=
  .element
    { content := .button
      label := text
      bindings := ElementBindings.ofList [⟨.click, action⟩]
      presentation := { className := "action-btn", dataAttrs := [("action", attrName)] } }
    [(.position 0, .text text)]

def mkRow (s : State) (id : Nat) : ChildAddress × View Action Nat :=
  let keyAddr : ChildAddress := .keyed ⟨1, 1, id⟩
  let val := lookupValue s.values id
  let rowView : View Action Nat :=
    .element
      { content := .container .div
        presentation := { className := "row-card", dataAttrs := [("row-key", toString id)] } }
      [ (.position 0, .element
          { content := .text .span s!"Row {id}"
            presentation := { className := "row-label", dataAttrs := [("row-label", toString id)] } }
          []),
        (.position 1, .element
          { content := .input { value := val, field := id, placeholder := s!"row-{id}" }
            label := s!"Row {id} input"
            presentation := { className := "row-input", dataAttrs := [("row-input", toString id)] } }
          []),
        (.position 2, .element
          { content := .container .div
            presentation := { className := "row-scroll", dataAttrs := [("row-scroll", toString id)] } }
          [ (.position 0, .element
              { content := .container .div
                presentation := { className := "row-scroll-inner", dataAttrs := [("row-scroll-inner", toString id)] } }
              [(.position 0, .text s!"Scrollable pane for row {id}")]) ]) ]
  (keyAddr, rowView)

def orderText (xs : List Nat) : String :=
  String.intercalate "," (xs.map toString)

def renderView (s : State) : View Action Nat :=
  let uniqueOrder := s.order.eraseDups
  .element
    { content := .container .main
      presentation := { className := "keyed-reorder-app", dataAttrs := [("app", "keyed-reorder")] } }
    [ (.position 0, .element
        { content := .text .p s!"ticks={s.ticks} order={orderText uniqueOrder}"
          presentation := { className := "status-badge", dataAttrs := [("role", "status-badge")] } }
        []),
      (.position 1, .element
        { content := .container .div
          presentation := { className := "toolbar", dataAttrs := [("role", "toolbar")] } }
        [ (.position 0, mkButton .headToTail "head-to-tail" "Head to Tail"),
          (.position 1, mkButton .tailToHead "tail-to-head" "Tail to Head"),
          (.position 2, mkButton .reverse "reverse" "Reverse"),
          (.position 3, mkButton .bumpTick "bump-tick" "Bump Tick"),
          (.position 4, mkButton .forceRow1 "force-row-1" "Force Row 1 Value") ]),
      (.position 2, .element
        { content := .container .div
          presentation := { className := "keyed-list", dataAttrs := [("role", "keyed-list")] } }
        (uniqueOrder.map (mkRow s))) ]

def emptyFallback : CheckedView Action Nat :=
  ⟨.element {} [], by simp [View.valid, ElementProps.valid]⟩

def checkedRender (s : State) : CheckedView Action Nat :=
  (checkView (renderView s)).getD emptyFallback

def handleAction (s : State) : Action → State
  | .headToTail => { s with order := rotateHeadToTail s.order, commits := s.commits + 1 }
  | .tailToHead => { s with order := rotateTailToHead s.order, commits := s.commits + 1 }
  | .reverse => { s with order := s.order.reverse, commits := s.commits + 1 }
  | .bumpTick => { s with ticks := s.ticks + 1, commits := s.commits + 1 }
  | .forceRow1 =>
      let nextTicks := s.ticks + 1
      { s with
          ticks := nextTicks
          values := updateValue s.values 1 s!"synced-{nextTicks}"
          commits := s.commits + 1 }

def producer : ProducerNeutral.Interface State Action Nat Unit Unit Meta Refusal where
  view := checkedRender
  readiness := fun _ => .acceptExternal
  prepare := fun s input _ =>
    match input with
    | .event action _ => .accepted (handleAction s action) [] ⟨.external, none⟩ true
    | .edit field text =>
        let next := { s with values := updateValue s.values field text, commits := s.commits + 1 }
        .accepted next [] ⟨.external, none⟩ true
    | .message _ => .accepted s [] ⟨.external, none⟩ true
  drain := fun _ _ => .notConsumed .deferred

def spec : Session2.Spec State Unit Meta Refusal CommandError InboundError Action Nat Unit where
  producer := producer
  unready := Session2.App.unready
  emptyDrain := .deferred
  consumedCause := fun _ => .denied
  commandImage := fun _ _ => .ok []
  decodeNamed := fun _ _ => .error .wrongModuleEpoch
  fuel := 64
  profile := ⟨⟨4, 512⟩, ⟨4, 512⟩⟩
  mode := .coordinator
  appCommit := fun s => ⟨s.commits⟩
  descriptor := "keyed-reorder-validation".toUTF8.data.toList

abbrev Ctx := Entry2.Context State Unit Meta Refusal CommandError InboundError Action Nat Unit

@[export lakeport_create]
def create (_ : Unit) : Except InitStage Ctx :=
  Root.contextWith (.ok spec : Except Unit _)
    (fun _ => (.ok initialState : Except Unit State))
    (fun sp dom => ⟨sp, .pending ⟨⟨42, 1, 1⟩, 65536, dom⟩⟩)

@[export lakeport_step]
def step (ctx : Ctx) (req : ByteArray) (publicCap heldCap : UInt32) : Stepped Ctx :=
  Root.stepWith Entry2.appAdapter ctx req publicCap heldCap

@[export lakeport_checkpoint]
def checkpoint (_ : Ctx) : ByteArray := ByteArray.empty

@[export lakeport_restore]
def restore (_ : ByteArray) (_ : UInt32) : Option Ctx := none

end KeyedReorderRoot
