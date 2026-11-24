import LakeportWeb.Entry2.Root
import LakeportWeb.Session2.App
import Lakeport.Producer.AppAdapter
import LakeportDataCodec.Payload

/-!
Compiled-Lean Windows Native Host Conformance Application (Shared Core + Proofs).

Built directly on the production `LakeportWeb.Entry2.Root` / `Session2` / `Producer.AppAdapter` /
`Lakeport.DataCodec` 177-module closure (Lean 4.35.0). Zero JS/WebView/remote fallback; zero
handcrafted C producer.

Exercises all Windows native host conformance gates:
- Gate 1: enabled & disabled clicks, Enter keyDown, Tab focus, Wire2 `FocusCommand`, `readOnly`
  input enforcement, `password` input isolation (never leaked in banner/text/UIA/canvas),
  single-line & multiline inputs, scroll container clipping, `<native-view>` child HWND mount/unmount.
- Gate 2: explicit `A11yProps` (`id`, `ariaLabel`, `ariaLabelledBy`, `ariaDisabled`, `tabIndex`,
  `focusCommand`) for live Win32 `WM_GETOBJECT` / UI Automation verification.
- Gate 3: canonical binary checkpoint codec (`encodeState` / `decodeState`) shared across two
  independently compiled DLL generations (`Gen1` adds `+1`, `Gen2` adds `+2`), plus negative
  `BadRestore` DLL.
- Gate 4: authored Lean 4 theorems over the actual `handleAction`, `handleEdit`,
  `bannerText`, `encodeState`, and `decodeState` definitions (kernel-checked and
  axiom-audited by `WindowsConformanceProofAudit.lean` when compiled with `lean.exe`).
-/

namespace WindowsConformance

open Lakeport Lakeport.Signals Lakeport.Web Lakeport.Web.Entry2 ViewApi
open Lakeport.DataCodec

abbrev Meta := Producer.AppAdapter.Metadata
abbrev Refusal := Producer.Refusal
abbrev CommandError := Producer.CommandBytes.EncodeError
abbrev InboundError := Session2.App.InboundError

/-- Semantic application actions bound to real UI controls. -/
inductive Action where
  | inc
  | disabledNoop
  | submitEnter
  | toggleNativeView
  | focusNotes
  deriving Repr, DecidableEq

/-- Canonical application state preserved across compiled-Lean DLL HMR generations. -/
structure State where
  counter : Nat
  enterCount : Nat
  textVal : String
  readonlyVal : String
  secretVal : String
  notesVal : String
  showNativeView : Bool
  focusTarget : Option String
  commits : Nat
  deriving Repr, DecidableEq

def initialState : State :=
  { counter := 0
    enterCount := 0
    textVal := "hello"
    readonlyVal := "LOCKED-RO"
    secretVal := ""
    notesVal := "line1\nline2"
    showNativeView := true
    focusTarget := none
    commits := 0 }

/-- Visible status banner. Intentionally omits `secretVal` (proved by `banner_independent_of_secret`). -/
def bannerText (genTag : String) (s : State) : String :=
  s!"{genTag} c={s.counter} enter={s.enterCount} ro={s.readonlyVal} nv={s.showNativeView} commits={s.commits}"

/-- Pure action transition parameterized by generation step delta (`1` in Gen1, `2` in Gen2). -/
def handleAction (delta : Nat) (s : State) : Action → State
  | .inc =>
      { s with counter := s.counter + delta, focusTarget := none, commits := s.commits + 1 }
  | .disabledNoop =>
      s
  | .submitEnter =>
      { s with enterCount := s.enterCount + 1, focusTarget := none, commits := s.commits + 1 }
  | .toggleNativeView =>
      { s with showNativeView := !s.showNativeView, focusTarget := none, commits := s.commits + 1 }
  | .focusNotes =>
      { s with focusTarget := some "notes-input", commits := s.commits + 1 }

/-- Pure field edit transition. Field 2 (`readonlyVal`) is unconditionally immutable. -/
def handleEdit (s : State) (field : Nat) (text : String) : State :=
  match field with
  | 1 => { s with textVal := text, focusTarget := none, commits := s.commits + 1 }
  | 2 => s
  | 3 => { s with secretVal := text, focusTarget := none, commits := s.commits + 1 }
  | 4 => { s with notesVal := text, focusTarget := none, commits := s.commits + 1 }
  | _ => s

def mkActionButton (idStr labelStr classStr : String) (action : Action) (enabled : Bool)
    (extraBindings : List (ElementBinding Action) := [])
    (extraUnique : ((⟨.click, action⟩ :: extraBindings).map (·.kind)).Nodup := by simp) :
    View Action Nat :=
  .element
    { content := .button
      label := labelStr
      enabled := enabled
      bindings := ElementBindings.ofList (⟨.click, action⟩ :: extraBindings) extraUnique
      presentation := { className := classStr, dataAttrs := [("id", idStr)] }
      a11y :=
        { id := some idStr
          ariaLabel := some labelStr
          ariaDisabled := if enabled then none else some true
          tabIndex := if enabled then some 0 else none } }
    [(.position 0, .text labelStr)]

def renderView (genTag : String) (s : State) : View Action Nat :=
  let textErr : Option String :=
    if s.textVal.startsWith "ERR:" then
      some "Validation error: value cannot start with ERR and must stay clear of the next input control"
    else
      none
  let scrollChildren : List (ChildAddress × View Action Nat) :=
    let base : List (ChildAddress × View Action Nat) :=
      [ (.position 0, .element
          { content := .text .p s!"Scroll marker top ({genTag})"
            presentation := { className := "scroll-item" }
            a11y := { id := some "scroll-top" } }
          []),
        (.position 1, .element
          { content := .input
              { value := "scroll-field"
                field := 5
                error := textErr
                placeholder := "Scrolled field"
                mode := .singleLine
                inputType := .text }
            label := "Scrolled validation field"
            presentation := { className := "field-input", dataAttrs := [("id", "scroll-err-input")] }
            a11y := { id := some "scroll-err-input", ariaLabel := some "Scrolled validation field", tabIndex := some 0 } }
          []),
        (.position 2, .element
          { content := .container .div
            presentation := { className := "scroll-tall" } }
          [(.position 0, .text "Tall scroll spacer")]),
        (.position 3, .element
          { content := .text .p "Scroll marker bottom"
            presentation := { className := "scroll-item" }
            a11y := { id := some "scroll-bottom" } }
          []) ]
    if s.showNativeView then
      base ++
        [ (.position 4, .element
            { content := .nativeView
                { viewType := "win32-probe"
                  properties := [("tag", .string genTag), ("counter", .integer (Int.ofNat s.counter))] }
              presentation := { className := "native-host", dataAttrs := [("id", "native-probe")] }
              a11y := { id := some "native-probe", ariaLabel := some "Native probe surface" } }
            []) ]
    else
      base
  .element
    { content := .container .main
      presentation := { className := "conformance-root", dataAttrs := [("gen", genTag)] }
      a11y :=
        { id := some "conformance-root"
          ariaLabel := some "Lakeport Windows Conformance"
          focusCommand := s.focusTarget.map FocusCommand.focus } }
    [ (.position 0, .element
        { content := .text .h1 (bannerText genTag s)
          presentation := { className := "status-banner unsupported-css-probe" }
          a11y := { id := some "status-banner", ariaLabel := some (bannerText genTag s) } }
        []),
      (.position 1, .element
        { content := .container .div
          presentation := { className := "toolbar" } }
        [ (.position 0, mkActionButton "btn-inc" "Increment" "btn btn-primary" .inc true),
          (.position 1, mkActionButton "btn-disabled" "Disabled Action" "btn btn-disabled" .disabledNoop false),
          (.position 2, mkActionButton "btn-toggle-nv" "Toggle Native View" "btn" .toggleNativeView true),
          (.position 3, mkActionButton "btn-focus-notes" "Focus Notes" "btn" .focusNotes true) ]),
      (.position 2, .element
        { content := .text .span "Editable text field"
          presentation := { className := "field-label" }
          a11y := { id := some "lbl-text" } }
        []),
      (.position 3, .element
        { content := .input
            { value := s.textVal
              field := 1
              error := textErr
              placeholder := "Type here"
              mode := .singleLine
              inputType := .text }
          label := "Editable text field"
          bindings := ElementBindings.ofList [⟨.keyDown, .submitEnter⟩]
          presentation := { className := "field-input", dataAttrs := [("id", "text-input")] }
          a11y := { id := some "text-input", ariaLabelledBy := some "lbl-text", tabIndex := some 0 } }
        []),
      (.position 4, .element
        { content := .input
            { value := s.readonlyVal
              field := 2
              placeholder := "Read-only"
              mode := .singleLine
              inputType := .text
              readOnly := true }
          label := "Read-only field"
          presentation := { className := "field-input field-ro", dataAttrs := [("id", "ro-input")] }
          a11y := { id := some "ro-input", ariaLabel := some "Read-only field", tabIndex := some 0 } }
        []),
      (.position 5, .element
        { content := .input
            { value := s.secretVal
              field := 3
              placeholder := "Password"
              mode := .singleLine
              inputType := .password }
          label := "Secret password"
          presentation := { className := "field-input field-secret", dataAttrs := [("id", "secret-input")] }
          a11y := { id := some "secret-input", ariaLabel := some "Secret password", tabIndex := some 0 } }
        []),
      (.position 6, .element
        { content := .input
            { value := s.notesVal
              field := 4
              placeholder := "Multiline notes"
              mode := .multiline
              inputType := .text }
          label := "Multiline notes"
          presentation := { className := "field-notes", dataAttrs := [("id", "notes-input")] }
          a11y := { id := some "notes-input", ariaLabel := some "Multiline notes", tabIndex := some 0 } }
        []),
      (.position 7, .element
        { content := .container .div
          presentation := { className := "scroll-pane", dataAttrs := [("id", "scroll-pane")] }
          a11y := { id := some "scroll-pane", ariaLabel := some "Conformance scroll region" } }
        scrollChildren) ]

def emptyFallback : CheckedView Action Nat :=
  ⟨.element {} [], by simp [View.valid, ElementProps.valid]⟩

def checkedRender (genTag : String) (s : State) : CheckedView Action Nat :=
  (checkView (renderView genTag s)).getD emptyFallback

/-! ### Canonical Binary Checkpoint Codec (`LWC1`) -/

def checkpointMagic : Bytes := [0x4C, 0x57, 0x43, 0x31]
def natWidthCap : Nat := 8
def stringByteCap : Nat := 65536

def boolToNat : Bool → Nat
  | false => 0
  | true => 1

def natToBool : Nat → Option Bool
  | 0 => some false
  | 1 => some true
  | _ => none

def encodeStateBytes (s : State) : Bytes :=
  checkpointMagic
    ++ natBytes s.counter
    ++ natBytes s.enterCount
    ++ stringBytes s.textVal
    ++ stringBytes s.readonlyVal
    ++ stringBytes s.secretVal
    ++ stringBytes s.notesVal
    ++ natBytes (boolToNat s.showNativeView)
    ++ natBytes s.commits

def encodeState (s : State) : ByteArray :=
  toArray (encodeStateBytes s)

def decodeStateCursor (c : Cursor) : Except Error State := do
  let (magic, c0) ← takeBytes 4 c
  if magic != checkpointMagic then
    .error .badMagic
  else
    let (counter, c1) ← readNat natWidthCap c0
    let (enterCount, c2) ← readNat natWidthCap c1
    let (textVal, c3) ← readString stringByteCap c2
    let (readonlyVal, c4) ← readString stringByteCap c3
    let (secretVal, c5) ← readString stringByteCap c4
    let (notesVal, c6) ← readString stringByteCap c5
    let (nvFlag, c7) ← readNat natWidthCap c6
    let (commits, c8) ← readNat natWidthCap c7
    if c8.remaining != 0 then
      .error .trailingBytes
    else
      match natToBool nvFlag with
      | none => .error .badTag
      | some showNativeView =>
          .ok
            { counter := counter
              enterCount := enterCount
              textVal := textVal
              readonlyVal := readonlyVal
              secretVal := secretVal
              notesVal := notesVal
              showNativeView := showNativeView
              focusTarget := none
              commits := commits }

def decodeState (ba : ByteArray) : Option State :=
  let bs := toList ba
  match decodeStateCursor ⟨bs, bs.length, rfl⟩ with
  | .ok s => some s
  | .error _ => none

/-! ### Production Session2 Producer & Spec Factory -/

def mkProducer (genTag : String) (delta : Nat) :
    ProducerNeutral.Interface State Action Nat Unit Unit Meta Refusal where
  view := checkedRender genTag
  readiness := fun _ => .acceptExternal
  prepare := fun s input _ =>
    match input with
    | .event action _ => .accepted (handleAction delta s action) [] ⟨.external, none⟩ true
    | .edit field text => .accepted (handleEdit s field text) [] ⟨.external, none⟩ true
    | .message _ => .accepted s [] ⟨.external, none⟩ true
  drain := fun _ _ => .notConsumed .deferred

def mkSpec (genTag : String) (delta : Nat) :
    Session2.Spec State Unit Meta Refusal CommandError InboundError Action Nat Unit where
  producer := mkProducer genTag delta
  unready := Session2.App.unready
  emptyDrain := .deferred
  consumedCause := fun _ => .denied
  commandImage := fun _ _ => .ok []
  decodeNamed := fun _ _ => .error .wrongModuleEpoch
  fuel := 64
  profile := ⟨⟨4, 512⟩, ⟨4, 512⟩⟩
  mode := .coordinator
  appCommit := fun s => ⟨s.commits⟩
  descriptor := s!"windows-conformance-{genTag}".toUTF8.data.toList

abbrev Ctx := Entry2.Context State Unit Meta Refusal CommandError InboundError Action Nat Unit

def createFor (genTag : String) (delta : Nat) : Except InitStage Ctx :=
  Root.contextWith (.ok (mkSpec genTag delta) : Except Unit _)
    (fun _ => (.ok initialState : Except Unit State))
    (fun sp dom => ⟨sp, .pending ⟨⟨42, 1, 1⟩, 65536, dom⟩⟩)

def stepFor (ctx : Ctx) (req : ByteArray) (publicCap heldCap : UInt32) : Stepped Ctx :=
  Root.stepWith Entry2.appAdapter ctx req publicCap heldCap

def checkpointFor (ctx : Ctx) : ByteArray :=
  match ctx.2 with
  | .pending p => encodeState p.genesis
  | .ready r => encodeState r.machine.domain

def restoreFor (genTag : String) (delta : Nat) (payload : ByteArray) (reload : UInt32) : Option Ctx :=
  match decodeState payload with
  | none => none
  | some dom =>
      some ⟨mkSpec genTag delta, .pending ⟨⟨42, 1, reload.toNat⟩, 65536, dom⟩⟩

/-! ### Authored Proofs (Kernel-Checked & Axiom-Audited by `WindowsConformanceProofAudit.lean`) -/

theorem inc_adds_delta (delta : Nat) (s : State) :
    (handleAction delta s .inc).counter = s.counter + delta ∧
    (handleAction delta s .inc).commits = s.commits + 1 := by
  simp [handleAction]

theorem disabled_noop_preserves_state (delta : Nat) (s : State) :
    handleAction delta s .disabledNoop = s := by
  rfl

theorem submit_enter_increments (delta : Nat) (s : State) :
    (handleAction delta s .submitEnter).enterCount = s.enterCount + 1 ∧
    (handleAction delta s .submitEnter).commits = s.commits + 1 := by
  simp [handleAction]

theorem readonly_edit_preserves_state (s : State) (text : String) :
    handleEdit s 2 text = s := by
  rfl

theorem text_edit_preserves_secret_and_readonly (s : State) (text : String) :
    (handleEdit s 1 text).textVal = text ∧
    (handleEdit s 1 text).readonlyVal = s.readonlyVal ∧
    (handleEdit s 1 text).secretVal = s.secretVal := by
  simp [handleEdit]

theorem secret_edit_isolates_plaintext_fields (s : State) (secret : String) :
    (handleEdit s 3 secret).secretVal = secret ∧
    (handleEdit s 3 secret).textVal = s.textVal ∧
    (handleEdit s 3 secret).readonlyVal = s.readonlyVal ∧
    (handleEdit s 3 secret).notesVal = s.notesVal := by
  simp [handleEdit]

theorem banner_independent_of_secret (genTag : String) (s : State) (a b : String) :
    bannerText genTag { s with secretVal := a } = bannerText genTag { s with secretVal := b } := by
  rfl

theorem toggle_native_view_involutive (delta : Nat) (s : State) :
    (handleAction delta (handleAction delta s .toggleNativeView) .toggleNativeView).showNativeView =
      s.showNativeView := by
  cases h : s.showNativeView <;> simp [handleAction, h]

private theorem natWidth_boolToNat (b : Bool) : natWidth (boolToNat b) ≤ natWidthCap := by
  cases b
  · simp [boolToNat, natWidth, natWidthCap]
  · simp [boolToNat, natWidth, natWidthCap]

private theorem natToBool_boolToNat (b : Bool) : natToBool (boolToNat b) = some b := by
  cases b <;> rfl

/-- Bounded state predicate matching wire checkpoint capacities (`natWidth ≤ 8`, strings `≤ 65536` UTF-8 bytes). -/
def StateWithinBounds (s : State) : Prop :=
  s.focusTarget = none ∧
  natWidth s.counter ≤ natWidthCap ∧
  natWidth s.enterCount ≤ natWidthCap ∧
  s.textVal.utf8ByteSize ≤ stringByteCap ∧
  s.readonlyVal.utf8ByteSize ≤ stringByteCap ∧
  s.secretVal.utf8ByteSize ≤ stringByteCap ∧
  s.notesVal.utf8ByteSize ≤ stringByteCap ∧
  natWidth s.commits ≤ natWidthCap

theorem decodeState_encodeState (s : State) (hb : StateWithinBounds s) :
    decodeState (encodeState s) = some s := by
  rcases hb with ⟨hFocus, hCnt, hEnt, hTxt, hRo, hSec, hNotes, hCom⟩
  have hCntR : natWidth s.counter < 2^32 := by unfold natWidthCap at hCnt; omega
  have hEntR : natWidth s.enterCount < 2^32 := by unfold natWidthCap at hEnt; omega
  have hTxtR : s.textVal.utf8ByteSize < 2^32 := by unfold stringByteCap at hTxt; omega
  have hRoR : s.readonlyVal.utf8ByteSize < 2^32 := by unfold stringByteCap at hRo; omega
  have hSecR : s.secretVal.utf8ByteSize < 2^32 := by unfold stringByteCap at hSec; omega
  have hNotesR : s.notesVal.utf8ByteSize < 2^32 := by unfold stringByteCap at hNotes; omega
  have hNv : natWidth (boolToNat s.showNativeView) ≤ natWidthCap := natWidth_boolToNat s.showNativeView
  have hNvR : natWidth (boolToNat s.showNativeView) < 2^32 := by unfold natWidthCap at hNv; omega
  have hComR : natWidth s.commits < 2^32 := by unfold natWidthCap at hCom; omega
  unfold decodeState encodeState
  dsimp only
  let emptyCur : Cursor := ⟨[], 0, rfl⟩
  have hCurEq : (⟨toList (toArray (encodeStateBytes s)), (toList (toArray (encodeStateBytes s))).length, rfl⟩ : Cursor) =
      prepend checkpointMagic
        (prepend (natBytes s.counter)
          (prepend (natBytes s.enterCount)
            (prepend (stringBytes s.textVal)
              (prepend (stringBytes s.readonlyVal)
                (prepend (stringBytes s.secretVal)
                  (prepend (stringBytes s.notesVal)
                    (prepend (natBytes (boolToNat s.showNativeView))
                      (prepend (natBytes s.commits) emptyCur)))))))) := by
    apply cursor_ext
    simp [list_array, encodeStateBytes, prepend, emptyCur, List.append_assoc]
  rw [hCurEq]
  have hMagicLen : checkpointMagic.length = 4 := rfl
  have hTake := hMagicLen ▸ take_bytes_roundtrip checkpointMagic
    (prepend (natBytes s.counter)
      (prepend (natBytes s.enterCount)
        (prepend (stringBytes s.textVal)
          (prepend (stringBytes s.readonlyVal)
            (prepend (stringBytes s.secretVal)
              (prepend (stringBytes s.notesVal)
                (prepend (natBytes (boolToNat s.showNativeView))
                  (prepend (natBytes s.commits) emptyCur))))))))
  simp only [decodeStateCursor, hTake, except_ok_bind, bne_self_eq_false, Bool.false_eq_true, ite_false,
    nat_roundtrip s.counter _ natWidthCap hCntR hCnt,
    nat_roundtrip s.enterCount _ natWidthCap hEntR hEnt,
    string_roundtrip s.textVal _ stringByteCap hTxtR hTxt,
    string_roundtrip s.readonlyVal _ stringByteCap hRoR hRo,
    string_roundtrip s.secretVal _ stringByteCap hSecR hSec,
    string_roundtrip s.notesVal _ stringByteCap hNotesR hNotes,
    nat_roundtrip (boolToNat s.showNativeView) _ natWidthCap hNvR hNv,
    nat_roundtrip s.commits _ natWidthCap hComR hCom,
    natToBool_boolToNat]
  cases s with
  | mk counter enterCount textVal readonlyVal secretVal notesVal showNativeView focusTarget commits =>
    simp at hFocus
    subst hFocus
    rfl

theorem decodeState_rejects_empty :
    decodeState ByteArray.empty = none := by
  rfl

theorem decodeState_rejects_bad_magic :
    decodeState (toArray [0, 0, 0, 0]) = none := by
  rfl

end WindowsConformance
