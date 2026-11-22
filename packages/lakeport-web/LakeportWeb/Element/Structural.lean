import Lakeport.Core.Element
import LakeportWeb.Element.Sequence
import LakeportSignals.Data
namespace Lakeport.Web.ElementWire.Structural
open ViewApi Lakeport.Signals
class Codec (α : Type) where
  put : α → Term
  get : Term → Option α
  inverse : ∀ a, get (put a) = some a
export Codec (put get)
@[simp] theorem option_apply_some (f : α → β) (a : α) : some f <*> some a = some (f a) := rfl
@[simp] theorem unit_unique (a : Unit) : a = () := by cases a; rfl
@[simp] theorem inverse [Codec α] (a : α) : get (put a) = some a := Codec.inverse a
/-- Primitive values remain primitive; physical limits are checked by the outer frame encoder. -/
def putNat : Nat → Term := Term.nat
def getNat : Term → Option Nat | .nat n => some n | _ => none
@[simp] theorem nat_inverse (n : Nat) : getNat (putNat n) = some n := rfl
instance : Codec Nat := ⟨putNat, getNat, nat_inverse⟩
def putInt : Int → Term := Term.int
def getInt : Term → Option Int | .int n => some n | _ => none
instance : Codec Int := ⟨putInt, getInt, fun _ => rfl⟩
instance : Codec Bool := ⟨Term.bool, (fun | .bool b => some b | _ => none), fun _ => rfl⟩
instance : Codec Unit := ⟨(fun _ => .unit), (fun | .unit => some () | _ => none), fun a => by cases a; rfl⟩
def putOption [Codec α] : Option α → Term
  | none => .none | some a => .some (put a)
def getOption [Codec α] : Term → Option (Option α)
  | .none => some none | .some a => some <$> get a | _ => none
instance [Codec α] : Codec (Option α) := ⟨putOption, getOption, fun a => by cases a <;> simp [putOption, getOption]⟩
def putList [Codec α] : List α → Term := Sequence.putSeq put
def getList [Codec α] : Term → Option (List α) := Sequence.getSeq get
instance [Codec α] : Codec (List α) := ⟨putList, getList, Sequence.getSeq_putSeq put get inverse⟩
def putPair [Codec α] [Codec β] (p : α × β) : Term := .pair (put p.1) (put p.2)
def getPair [Codec α] [Codec β] : Term → Option (α × β)
  | .pair a b => Prod.mk <$> get a <*> get b | _ => none
instance [Codec α] [Codec β] : Codec (α × β) := ⟨putPair, getPair, fun a => by cases a; simp [putPair, getPair]⟩
def putElementEventKind : ElementEventKind → Term
  | .click => .nat 0
  | .pointerDown => .nat 1
  | .pointerMove => .nat 2
  | .pointerUp => .nat 3
  | .pointerCancel => .nat 4
  | .keyDown => .nat 5
  | .keyUp => .nat 6
  | .focus => .nat 7
  | .blur => .nat 8
  | .scroll => .nat 9
  | .touchStart => .nat 10
  | .touchMove => .nat 11
  | .touchEnd => .nat 12
  | .touchCancel => .nat 13
  | .pan => .nat 14
  | .pinch => .nat 15
  | .swipe => .nat 16
  | .change => .nat 17
  | .submit => .nat 18
  | .close => .nat 19
  | .pointerEnter => .nat 20
  | .pointerLeave => .nat 21
  | .wheel => .nat 22
  | .doubleClick => .nat 23
  | .contextMenu => .nat 24
  | .longPress => .nat 25
  | .beforeInput => .nat 26
def getElementEventKind : Term → Option ElementEventKind
  | .nat 0 => some .click
  | .nat 1 => some .pointerDown
  | .nat 2 => some .pointerMove
  | .nat 3 => some .pointerUp
  | .nat 4 => some .pointerCancel
  | .nat 5 => some .keyDown
  | .nat 6 => some .keyUp
  | .nat 7 => some .focus
  | .nat 8 => some .blur
  | .nat 9 => some .scroll
  | .nat 10 => some .touchStart
  | .nat 11 => some .touchMove
  | .nat 12 => some .touchEnd
  | .nat 13 => some .touchCancel
  | .nat 14 => some .pan
  | .nat 15 => some .pinch
  | .nat 16 => some .swipe
  | .nat 17 => some .change
  | .nat 18 => some .submit
  | .nat 19 => some .close
  | .nat 20 => some .pointerEnter
  | .nat 21 => some .pointerLeave
  | .nat 22 => some .wheel
  | .nat 23 => some .doubleClick
  | .nat 24 => some .contextMenu
  | .nat 25 => some .longPress
  | .nat 26 => some .beforeInput
  | _ => none
instance : Codec ElementEventKind := ⟨putElementEventKind, getElementEventKind, fun a => by cases a <;> rfl⟩
def putString : String → Term := Term.string
def getString : Term → Option String | .string s => some s | _ => none
instance : Codec String := ⟨putString, getString, fun _ => rfl⟩
def putImageFit : ImageFit → Term
  | .contain => .nat 0
  | .cover => .nat 1
  | .fill => .nat 2
  | .none => .nat 3
  | .scaleDown => .nat 4
def getImageFit : Term → Option ImageFit
  | .nat 0 => some .contain
  | .nat 1 => some .cover
  | .nat 2 => some .fill
  | .nat 3 => some .none
  | .nat 4 => some .scaleDown
  | _ => none
instance : Codec ImageFit := ⟨putImageFit, getImageFit, fun a => by cases a <;> rfl⟩
def putImageLoading : ImageLoading → Term
  | .eager => .nat 0
  | .lazy => .nat 1
def getImageLoading : Term → Option ImageLoading
  | .nat 0 => some .eager
  | .nat 1 => some .lazy
  | _ => none
instance : Codec ImageLoading := ⟨putImageLoading, getImageLoading, fun a => by cases a <;> rfl⟩
def putImageDecoding : ImageDecoding → Term
  | .auto => .nat 0
  | .sync => .nat 1
  | .async => .nat 2
def getImageDecoding : Term → Option ImageDecoding
  | .nat 0 => some .auto
  | .nat 1 => some .sync
  | .nat 2 => some .async
  | _ => none
instance : Codec ImageDecoding := ⟨putImageDecoding, getImageDecoding, fun a => by cases a <;> rfl⟩
def putSvgKind : SvgKind → Term
  | .svg => .nat 0
  | .path => .nat 1
  | .circle => .nat 2
  | .rect => .nat 3
  | .line => .nat 4
  | .polyline => .nat 5
  | .polygon => .nat 6
  | .ellipse => .nat 7
  | .group => .nat 8
  | .defs => .nat 9
  | .linearGradient => .nat 10
  | .radialGradient => .nat 11
  | .clipPath => .nat 12
  | .stop => .nat 13
def getSvgKind : Term → Option SvgKind
  | .nat 0 => some .svg
  | .nat 1 => some .path
  | .nat 2 => some .circle
  | .nat 3 => some .rect
  | .nat 4 => some .line
  | .nat 5 => some .polyline
  | .nat 6 => some .polygon
  | .nat 7 => some .ellipse
  | .nat 8 => some .group
  | .nat 9 => some .defs
  | .nat 10 => some .linearGradient
  | .nat 11 => some .radialGradient
  | .nat 12 => some .clipPath
  | .nat 13 => some .stop
  | _ => none
instance : Codec SvgKind := ⟨putSvgKind, getSvgKind, fun a => by cases a <;> rfl⟩
def putSvgAttribute : SvgAttribute → Term
  | .viewBox => .nat 0
  | .d => .nat 1
  | .cx => .nat 2
  | .cy => .nat 3
  | .r => .nat 4
  | .x => .nat 5
  | .y => .nat 6
  | .width => .nat 7
  | .height => .nat 8
  | .rx => .nat 9
  | .ry => .nat 10
  | .x1 => .nat 11
  | .y1 => .nat 12
  | .x2 => .nat 13
  | .y2 => .nat 14
  | .points => .nat 15
  | .fill => .nat 16
  | .stroke => .nat 17
  | .strokeWidth => .nat 18
  | .strokeLinecap => .nat 19
  | .strokeLinejoin => .nat 20
  | .fillRule => .nat 21
  | .clipRule => .nat 22
  | .opacity => .nat 23
  | .transform => .nat 24
  | .fillOpacity => .nat 25
  | .strokeOpacity => .nat 26
  | .clipPath => .nat 27
  | .id => .nat 28
  | .offset => .nat 29
  | .stopColor => .nat 30
  | .stopOpacity => .nat 31
  | .gradientUnits => .nat 32
  | .gradientTransform => .nat 33
  | .fx => .nat 34
  | .fy => .nat 35
  | .clipPathUnits => .nat 36
def getSvgAttribute : Term → Option SvgAttribute
  | .nat 0 => some .viewBox
  | .nat 1 => some .d
  | .nat 2 => some .cx
  | .nat 3 => some .cy
  | .nat 4 => some .r
  | .nat 5 => some .x
  | .nat 6 => some .y
  | .nat 7 => some .width
  | .nat 8 => some .height
  | .nat 9 => some .rx
  | .nat 10 => some .ry
  | .nat 11 => some .x1
  | .nat 12 => some .y1
  | .nat 13 => some .x2
  | .nat 14 => some .y2
  | .nat 15 => some .points
  | .nat 16 => some .fill
  | .nat 17 => some .stroke
  | .nat 18 => some .strokeWidth
  | .nat 19 => some .strokeLinecap
  | .nat 20 => some .strokeLinejoin
  | .nat 21 => some .fillRule
  | .nat 22 => some .clipRule
  | .nat 23 => some .opacity
  | .nat 24 => some .transform
  | .nat 25 => some .fillOpacity
  | .nat 26 => some .strokeOpacity
  | .nat 27 => some .clipPath
  | .nat 28 => some .id
  | .nat 29 => some .offset
  | .nat 30 => some .stopColor
  | .nat 31 => some .stopOpacity
  | .nat 32 => some .gradientUnits
  | .nat 33 => some .gradientTransform
  | .nat 34 => some .fx
  | .nat 35 => some .fy
  | .nat 36 => some .clipPathUnits
  | _ => none
instance : Codec SvgAttribute := ⟨putSvgAttribute, getSvgAttribute, fun a => by cases a <;> rfl⟩
def putAnimationEasing : AnimationEasing → Term
  | .linear => .nat 0
  | .ease => .nat 1
  | .easeIn => .nat 2
  | .easeOut => .nat 3
  | .easeInOut => .nat 4
def getAnimationEasing : Term → Option AnimationEasing
  | .nat 0 => some .linear
  | .nat 1 => some .ease
  | .nat 2 => some .easeIn
  | .nat 3 => some .easeOut
  | .nat 4 => some .easeInOut
  | _ => none
instance : Codec AnimationEasing := ⟨putAnimationEasing, getAnimationEasing, fun a => by cases a <;> rfl⟩
def arrayOfList : List NativeValue → NativeArray
  | [] => .nil | v :: vs => .cons v (arrayOfList vs)
def objectOfList : List (String × NativeValue) → NativeObject
  | [] => .nil | (k,v) :: vs => .cons k v (objectOfList vs)
def arrayToList : NativeArray → List NativeValue
  | .nil => [] | .cons v vs => v :: arrayToList vs
def objectToList : NativeObject → List (String × NativeValue)
  | .nil => [] | .cons k v vs => (k,v) :: objectToList vs
@[simp] theorem array_list_inverse (a : NativeArray) : arrayOfList (arrayToList a) = a := by
  cases a <;> simp [arrayOfList, arrayToList, array_list_inverse]
@[simp] theorem object_list_inverse (a : NativeObject) : objectOfList (objectToList a) = a := by
  cases a <;> simp [objectOfList, objectToList, object_list_inverse]
@[simp] theorem list_array_inverse (xs : List NativeValue) : arrayToList (arrayOfList xs) = xs := by
  induction xs <;> simp_all [arrayToList, arrayOfList]
@[simp] theorem list_object_inverse (xs : List (String × NativeValue)) : objectToList (objectOfList xs) = xs := by
  induction xs with
  | nil => rfl
  | cons x xs ih => cases x; simp [objectToList, objectOfList, ih]
mutual
def putNativeValue : NativeValue → Term
  | .null => .ctor 0 0 .unit
  | .boolean v => .ctor 0 1 (.pair (put v) .unit)
  | .integer v => .ctor 0 2 (.pair (put v) .unit)
  | .string v => .ctor 0 3 (.pair (put v) .unit)
  | .array a => .ctor 0 4 (.pair (Sequence.putSeq id (arrayTerms a)) .unit)
  | .object o => .ctor 0 5 (.pair (Sequence.putSeq id (objectTerms o)) .unit)
def arrayTerms : NativeArray → List Term
  | .nil => [] | .cons v vs => putNativeValue v :: arrayTerms vs
def objectTerms : NativeObject → List Term
  | .nil => [] | .cons k v vs => .pair (put k) (putNativeValue v) :: objectTerms vs
end
mutual
def getNativeValue : Term → Option NativeValue
  | .ctor 0 0 .unit => some .null
  | .ctor 0 1 (.pair v .unit) => NativeValue.boolean <$> get v
  | .ctor 0 2 (.pair v .unit) => NativeValue.integer <$> get v
  | .ctor 0 3 (.pair v .unit) => NativeValue.string <$> get v
  | .ctor 0 4 (.pair a .unit) => (fun xs => NativeValue.array (arrayOfList xs)) <$> getArrayList a
  | .ctor 0 5 (.pair a .unit) => (fun xs => NativeValue.object (objectOfList xs)) <$> getObjectList a
  | _ => none
def getArrayList : Term → Option (List NativeValue)
  | .ctor 1 0 .unit => some []
  | .ctor 1 1 t => (fun a => [a]) <$> getNativeValue t
  | .ctor 1 2 (.pair l r) => List.append <$> getArrayList l <*> getArrayList r
  | _ => none
def getObjectList : Term → Option (List (String × NativeValue))
  | .ctor 1 0 .unit => some []
  | .ctor 1 1 (.pair k v) => (fun k v => [(k,v)]) <$> get k <*> getNativeValue v
  | .ctor 1 2 (.pair l r) => List.append <$> getObjectList l <*> getObjectList r
  | _ => none
end
theorem getArrayList_eq (t : Term) :
    getArrayList t = Sequence.getSeq getNativeValue t := by
  unfold getArrayList
  split
  · rfl
  · rfl
  · rename_i x l r
    rw [getArrayList_eq l, getArrayList_eq r, Sequence.getSeq]
    cases Sequence.getSeq getNativeValue l <;> cases Sequence.getSeq getNativeValue r <;> rfl
  · unfold Sequence.getSeq
    split <;> simp_all
termination_by sizeOf t

def getNativeEntry : Term → Option (String × NativeValue)
  | .pair k v => Prod.mk <$> get k <*> getNativeValue v
  | _ => none
theorem getObjectList_eq (t : Term) :
    getObjectList t = Sequence.getSeq getNativeEntry t := by
  unfold getObjectList
  split
  · rfl
  · rename_i x k v
    change _ = (fun a => [a]) <$> (Prod.mk <$> get k <*> getNativeValue v)
    cases (get k : Option String) <;> cases getNativeValue v <;> rfl
  · rename_i x l r
    rw [getObjectList_eq l, getObjectList_eq r, Sequence.getSeq]
    cases Sequence.getSeq getNativeEntry l <;> cases Sequence.getSeq getNativeEntry r <;> rfl
  · unfold Sequence.getSeq
    split
    · simp_all
    · rename_i a b payload h0 h1 h2
      cases payload <;> simp_all [getNativeEntry]
    · simp_all
    · rfl
termination_by sizeOf t
mutual
@[simp] theorem inverseNativeValue (a : NativeValue) : getNativeValue (putNativeValue a) = some a := by
  cases a <;> simp [putNativeValue, getNativeValue, getArrayList_eq, getObjectList_eq,
    Sequence.getSeq_putSeq_mapM, inverseArrayTerms, inverseObjectTerms]
@[simp] theorem inverseArrayTerms (a : NativeArray) :
    (arrayTerms a).mapM getNativeValue = some (arrayToList a) := by
  cases a <;> simp [arrayTerms, arrayToList, inverseNativeValue, inverseArrayTerms]
@[simp] theorem inverseObjectTerms (a : NativeObject) :
    (objectTerms a).mapM getNativeEntry = some (objectToList a) := by
  cases a <;> simp [objectTerms, objectToList, getNativeEntry, inverseNativeValue, inverseObjectTerms]
end
instance : Codec NativeValue := ⟨putNativeValue, getNativeValue, inverseNativeValue⟩
def putNativeArray (a : NativeArray) : Term := Sequence.putSeq id (arrayTerms a)
def getNativeArray (t : Term) : Option NativeArray := arrayOfList <$> getArrayList t
def putNativeObject (a : NativeObject) : Term := Sequence.putSeq id (objectTerms a)
def getNativeObject (t : Term) : Option NativeObject := objectOfList <$> getObjectList t
@[simp] theorem inverseNativeArray (a : NativeArray) : getNativeArray (putNativeArray a) = some a := by
  simp [getNativeArray, putNativeArray, getArrayList_eq, Sequence.getSeq_putSeq_mapM]
@[simp] theorem inverseNativeObject (a : NativeObject) : getNativeObject (putNativeObject a) = some a := by
  simp [getNativeObject, putNativeObject, getObjectList_eq, Sequence.getSeq_putSeq_mapM]
instance : Codec NativeArray := ⟨putNativeArray, getNativeArray, inverseNativeArray⟩
instance : Codec NativeObject := ⟨putNativeObject, getNativeObject, inverseNativeObject⟩
def putModifiers (a : Modifiers) : Term := .pair (put a.shift) (.pair (put a.control) (.pair (put a.alt) (.pair (put a.meta) (.unit))))
def getModifiers : Term → Option (Modifiers)
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.unit)))) => pure (fun x0 x1 x2 x3 => (⟨x0,x1,x2,x3⟩ : Modifiers)) <*> get x0 <*> get x1 <*> get x2 <*> get x3
  | _ => none
instance : Codec (Modifiers) := ⟨putModifiers, getModifiers, fun a => by cases a; simp [putModifiers, getModifiers]⟩
def putPointerData (a : PointerData) : Term := .pair (put a.pointerId) (.pair (put a.x) (.pair (put a.y) (.pair (put a.buttons) (.pair (put a.pressure) (.pair (put a.modifiers) (.unit))))))
def getPointerData : Term → Option (PointerData)
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.pair x5 (.unit)))))) => pure (fun x0 x1 x2 x3 x4 x5 => (⟨x0,x1,x2,x3,x4,x5⟩ : PointerData)) <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4 <*> get x5
  | _ => none
instance : Codec (PointerData) := ⟨putPointerData, getPointerData, fun a => by cases a; simp [putPointerData, getPointerData]⟩
def putKeyData (a : KeyData) : Term := .pair (put a.key) (.pair (put a.code) (.pair (put a.repeat) (.pair (put a.modifiers) (.unit))))
def getKeyData : Term → Option (KeyData)
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.unit)))) => pure (fun x0 x1 x2 x3 => (⟨x0,x1,x2,x3⟩ : KeyData)) <*> get x0 <*> get x1 <*> get x2 <*> get x3
  | _ => none
instance : Codec (KeyData) := ⟨putKeyData, getKeyData, fun a => by cases a; simp [putKeyData, getKeyData]⟩
def putScrollData (a : ScrollData) : Term := .pair (put a.x) (.pair (put a.y) (.pair (put a.deltaX) (.pair (put a.deltaY) (.unit))))
def getScrollData : Term → Option (ScrollData)
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.unit)))) => pure (fun x0 x1 x2 x3 => (⟨x0,x1,x2,x3⟩ : ScrollData)) <*> get x0 <*> get x1 <*> get x2 <*> get x3
  | _ => none
instance : Codec (ScrollData) := ⟨putScrollData, getScrollData, fun a => by cases a; simp [putScrollData, getScrollData]⟩
def putGestureData (a : GestureData) : Term := .pair (put a.x) (.pair (put a.y) (.pair (put a.deltaX) (.pair (put a.deltaY) (.pair (put a.scale) (.unit)))))
def getGestureData : Term → Option (GestureData)
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.unit))))) => pure (fun x0 x1 x2 x3 x4 => (⟨x0,x1,x2,x3,x4⟩ : GestureData)) <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4
  | _ => none
instance : Codec (GestureData) := ⟨putGestureData, getGestureData, fun a => by cases a; simp [putGestureData, getGestureData]⟩
def putWheelData (a : WheelData) : Term := .pair (put a.x) (.pair (put a.y) (.pair (put a.deltaX) (.pair (put a.deltaY) (.pair (put a.deltaZ) (.pair (put a.deltaMode) (.pair (put a.modifiers) .unit))))))
def getWheelData : Term → Option WheelData
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.pair x5 (.pair x6 .unit)))))) =>
      pure (fun x0 x1 x2 x3 x4 x5 x6 => (⟨x0,x1,x2,x3,x4,x5,x6⟩ : WheelData)) <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4 <*> get x5 <*> get x6
  | _ => none
instance : Codec WheelData := ⟨putWheelData, getWheelData, fun a => by cases a; simp [putWheelData, getWheelData]⟩
def putSelectionDirection : SelectionDirection → Term
  | .forward => .nat 0
  | .backward => .nat 1
  | .none => .nat 2
def getSelectionDirection : Term → Option SelectionDirection
  | .nat 0 => some .forward
  | .nat 1 => some .backward
  | .nat 2 => some .none
  | _ => none
instance : Codec SelectionDirection := ⟨putSelectionDirection, getSelectionDirection, fun a => by cases a <;> rfl⟩
def putSelectionRange (a : SelectionRange) : Term := .pair (put a.start) (.pair (put a.end) (.pair (put a.direction) .unit))
def getSelectionRange : Term → Option SelectionRange
  | .pair x0 (.pair x1 (.pair x2 .unit)) => pure (fun x0 x1 x2 => (⟨x0,x1,x2⟩ : SelectionRange)) <*> get x0 <*> get x1 <*> get x2
  | _ => none
instance : Codec SelectionRange := ⟨putSelectionRange, getSelectionRange, fun a => by cases a; simp [putSelectionRange, getSelectionRange]⟩
def putCompositionState (a : CompositionState) : Term := .pair (put a.active) (.pair (put a.text) (.pair (put a.rangeStart) (.pair (put a.rangeEnd) .unit)))
def getCompositionState : Term → Option CompositionState
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 .unit))) => pure (fun x0 x1 x2 x3 => (⟨x0,x1,x2,x3⟩ : CompositionState)) <*> get x0 <*> get x1 <*> get x2 <*> get x3
  | _ => none
instance : Codec CompositionState := ⟨putCompositionState, getCompositionState, fun a => by cases a; simp [putCompositionState, getCompositionState]⟩
def putBeforeInputKind : BeforeInputKind → Term
  | .replaceRange => .nat 0
  | .insertText => .nat 1
  | .deleteBackward => .nat 2
  | .deleteForward => .nat 3
  | .undo => .nat 4
  | .redo => .nat 5
  | .insertCompositionText => .nat 6
  | .deleteByComposition => .nat 7
def getBeforeInputKind : Term → Option BeforeInputKind
  | .nat 0 => some .replaceRange
  | .nat 1 => some .insertText
  | .nat 2 => some .deleteBackward
  | .nat 3 => some .deleteForward
  | .nat 4 => some .undo
  | .nat 5 => some .redo
  | .nat 6 => some .insertCompositionText
  | .nat 7 => some .deleteByComposition
  | _ => none
instance : Codec BeforeInputKind := ⟨putBeforeInputKind, getBeforeInputKind, fun a => by cases a <;> rfl⟩
def putBeforeInputDelta (a : BeforeInputDelta) : Term := .pair (put a.kind) (.pair (put a.text) (.pair (put a.rangeStart) (.pair (put a.rangeEnd) (.pair (put a.composition) (.pair (put a.isComposing) .unit)))))
def getBeforeInputDelta : Term → Option BeforeInputDelta
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.pair x5 .unit))))) =>
      pure (fun x0 x1 x2 x3 x4 x5 => (⟨x0,x1,x2,x3,x4,x5⟩ : BeforeInputDelta)) <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4 <*> get x5
  | _ => none
instance : Codec BeforeInputDelta := ⟨putBeforeInputDelta, getBeforeInputDelta, fun a => by cases a; simp [putBeforeInputDelta, getBeforeInputDelta]⟩
def putEventPhase : EventPhase → Term
  | .capture => .nat 0
  | .atTarget => .nat 1
  | .bubble => .nat 2
def getEventPhase : Term → Option EventPhase
  | .nat 0 => some .capture
  | .nat 1 => some .atTarget
  | .nat 2 => some .bubble
  | _ => none
instance : Codec EventPhase := ⟨putEventPhase, getEventPhase, fun a => by cases a <;> rfl⟩
def putEventPropagationPolicy (a : EventPropagationPolicy) : Term := .pair (put a.phase) (.pair (put a.preventDefault) (.pair (put a.stopPropagation) (.pair (put a.passive) .unit)))
def getEventPropagationPolicy : Term → Option EventPropagationPolicy
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 .unit))) =>
      pure (fun x0 x1 x2 x3 => (⟨x0,x1,x2,x3⟩ : EventPropagationPolicy)) <*> get x0 <*> get x1 <*> get x2 <*> get x3
  | _ => none
instance : Codec EventPropagationPolicy := ⟨putEventPropagationPolicy, getEventPropagationPolicy, fun a => by cases a; simp [putEventPropagationPolicy, getEventPropagationPolicy]⟩
def putEventBindingPolicy (a : EventBindingPolicy) : Term := .pair (put a.kind) (.pair (put a.policy) .unit)
def getEventBindingPolicy : Term → Option EventBindingPolicy
  | .pair x0 (.pair x1 .unit) => pure (fun x0 x1 => (⟨x0,x1⟩ : EventBindingPolicy)) <*> get x0 <*> get x1
  | _ => none
instance : Codec EventBindingPolicy := ⟨putEventBindingPolicy, getEventBindingPolicy, fun a => by cases a; simp [putEventBindingPolicy, getEventBindingPolicy]⟩
def putNodeRef (a : NodeRef) : Term := .pair (put a.id) (.pair (put a.tag) .unit)
def getNodeRef : Term → Option NodeRef
  | .pair x0 (.pair x1 .unit) => pure (fun x0 x1 => (⟨x0,x1⟩ : NodeRef)) <*> get x0 <*> get x1
  | _ => none
instance : Codec NodeRef := ⟨putNodeRef, getNodeRef, fun a => by cases a; simp [putNodeRef, getNodeRef]⟩
def putLifecycleHooks (a : LifecycleHooks) : Term := .pair (put a.key) (.pair (put a.onMount) (.pair (put a.onUnmount) .unit))
def getLifecycleHooks : Term → Option LifecycleHooks
  | .pair x0 (.pair x1 (.pair x2 .unit)) => pure (fun x0 x1 x2 => (⟨x0,x1,x2⟩ : LifecycleHooks)) <*> get x0 <*> get x1 <*> get x2
  | _ => none
instance : Codec LifecycleHooks := ⟨putLifecycleHooks, getLifecycleHooks, fun a => by cases a; simp [putLifecycleHooks, getLifecycleHooks]⟩
def putImageProps (a : ImageProps) : Term := .pair (put a.src) (.pair (put a.alt) (.pair (put a.fit) (.pair (put a.width) (.pair (put a.height) (.pair (put a.loading) (.pair (put a.decoding) (.unit)))))))
def getImageProps : Term → Option (ImageProps)
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.pair x5 (.pair x6 (.unit))))))) => pure (fun x0 x1 x2 x3 x4 x5 x6 => (⟨x0,x1,x2,x3,x4,x5,x6⟩ : ImageProps)) <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4 <*> get x5 <*> get x6
  | _ => none
instance : Codec (ImageProps) := ⟨putImageProps, getImageProps, fun a => by cases a; simp [putImageProps, getImageProps]⟩
def putSvgProps (a : SvgProps) : Term := .pair (put a.kind) (.pair (put a.attributes) (.unit))
def getSvgProps : Term → Option (SvgProps)
  | .pair x0 (.pair x1 (.unit)) => pure (fun x0 x1 => (⟨x0,x1⟩ : SvgProps)) <*> get x0 <*> get x1
  | _ => none
instance : Codec (SvgProps) := ⟨putSvgProps, getSvgProps, fun a => by cases a; simp [putSvgProps, getSvgProps]⟩
def putNativeViewProps (a : NativeViewProps) : Term := .pair (put a.viewType) (.pair (put a.properties) (.unit))
def getNativeViewProps : Term → Option (NativeViewProps)
  | .pair x0 (.pair x1 (.unit)) => pure (fun x0 x1 => (⟨x0,x1⟩ : NativeViewProps)) <*> get x0 <*> get x1
  | _ => none
instance : Codec (NativeViewProps) := ⟨putNativeViewProps, getNativeViewProps, fun a => by cases a; simp [putNativeViewProps, getNativeViewProps]⟩
def putRouterProps (a : RouterProps) : Term := .pair (put a.url) (.pair (put a.canGoBack) (.pair (put a.title) (.unit)))
def getRouterProps : Term → Option (RouterProps)
  | .pair x0 (.pair x1 (.pair x2 (.unit))) => pure (fun x0 x1 x2 => (⟨x0,x1,x2⟩ : RouterProps)) <*> get x0 <*> get x1 <*> get x2
  | _ => none
instance : Codec (RouterProps) := ⟨putRouterProps, getRouterProps, fun a => by cases a; simp [putRouterProps, getRouterProps]⟩
def putFlipProps (a : FlipProps) : Term := .pair (put a.identity) (.pair (put a.durationMs) (.pair (put a.easing) (.unit)))
def getFlipProps : Term → Option (FlipProps)
  | .pair x0 (.pair x1 (.pair x2 (.unit))) => pure (fun x0 x1 x2 => (⟨x0,x1,x2⟩ : FlipProps)) <*> get x0 <*> get x1 <*> get x2
  | _ => none
instance : Codec (FlipProps) := ⟨putFlipProps, getFlipProps, fun a => by cases a; simp [putFlipProps, getFlipProps]⟩
def putElementBindingUnit (a : ElementBinding Unit) : Term := .pair (put a.kind) (.pair (put a.handler) (.unit))
def getElementBindingUnit : Term → Option (ElementBinding Unit)
  | .pair x0 (.pair x1 (.unit)) => pure (fun x0 x1 => (⟨x0,x1⟩ : ElementBinding Unit)) <*> get x0 <*> get x1
  | _ => none
instance : Codec (ElementBinding Unit) := ⟨putElementBindingUnit, getElementBindingUnit, fun a => by cases a; simp [putElementBindingUnit, getElementBindingUnit]⟩
def putBindings (b : ElementBindings Unit) : Term := put b.values
def getBindings (t : Term) : Option (ElementBindings Unit) := do
  let values ← (get t : Option (List (ElementBinding Unit)))
  ElementBindings.check values
instance : Codec (ElementBindings Unit) := ⟨putBindings, getBindings, fun b => by
  simp [putBindings, getBindings, ElementBindings.check_values]
⟩
def putContainerTag : ContainerTag → Term
  | .div => .nat 0
  | .span => .nat 1
  | .header => .nat 2
  | .«section» => .nat 3
  | .main => .nat 4
  | .aside => .nat 5
  | .footer => .nat 6
  | .nav => .nat 7
  | .h1 => .nat 8
  | .h2 => .nat 9
  | .h3 => .nat 10
  | .p => .nat 11
  | .article => .nat 12
  | .ul => .nat 13
  | .ol => .nat 14
  | .li => .nat 15
  | .table => .nat 16
  | .thead => .nat 17
  | .tbody => .nat 18
  | .tfoot => .nat 19
  | .tr => .nat 20
  | .th => .nat 21
  | .td => .nat 22
  | .h4 => .nat 23
  | .h5 => .nat 24
  | .h6 => .nat 25
  | .code => .nat 26
  | .pre => .nat 27
  | .fieldset => .nat 28
  | .legend => .nat 29
def getContainerTag : Term → Option ContainerTag
  | .nat 0 => some .div
  | .nat 1 => some .span
  | .nat 2 => some .header
  | .nat 3 => some .«section»
  | .nat 4 => some .main
  | .nat 5 => some .aside
  | .nat 6 => some .footer
  | .nat 7 => some .nav
  | .nat 8 => some .h1
  | .nat 9 => some .h2
  | .nat 10 => some .h3
  | .nat 11 => some .p
  | .nat 12 => some .article
  | .nat 13 => some .ul
  | .nat 14 => some .ol
  | .nat 15 => some .li
  | .nat 16 => some .table
  | .nat 17 => some .thead
  | .nat 18 => some .tbody
  | .nat 19 => some .tfoot
  | .nat 20 => some .tr
  | .nat 21 => some .th
  | .nat 22 => some .td
  | .nat 23 => some .h4
  | .nat 24 => some .h5
  | .nat 25 => some .h6
  | .nat 26 => some .code
  | .nat 27 => some .pre
  | .nat 28 => some .fieldset
  | .nat 29 => some .legend
  | _ => none
instance : Codec ContainerTag := ⟨putContainerTag, getContainerTag, fun a => by cases a <;> rfl⟩
def putTextTag : TextTag → Term
  | .span => .nat 0
  | .h1 => .nat 1
  | .h2 => .nat 2
  | .h3 => .nat 3
  | .p => .nat 4
  | .h4 => .nat 5
  | .h5 => .nat 6
  | .h6 => .nat 7
  | .code => .nat 8
  | .pre => .nat 9
def getTextTag : Term → Option TextTag
  | .nat 0 => some .span
  | .nat 1 => some .h1
  | .nat 2 => some .h2
  | .nat 3 => some .h3
  | .nat 4 => some .p
  | .nat 5 => some .h4
  | .nat 6 => some .h5
  | .nat 7 => some .h6
  | .nat 8 => some .code
  | .nat 9 => some .pre
  | _ => none
instance : Codec TextTag := ⟨putTextTag, getTextTag, fun a => by cases a <;> rfl⟩
def putInputMode : InputMode → Term
  | .singleLine => .nat 0
  | .multiline => .nat 1
def getInputMode : Term → Option InputMode
  | .nat 0 => some .singleLine
  | .nat 1 => some .multiline
  | _ => none
instance : Codec InputMode := ⟨putInputMode, getInputMode, fun a => by cases a <;> rfl⟩
def putInputType : InputType → Term
  | .text => .nat 0
  | .password => .nat 1
  | .email => .nat 2
  | .number => .nat 3
  | .search => .nat 4
  | .tel => .nat 5
  | .url => .nat 6
  | .date => .nat 7
  | .checkbox => .nat 8
  | .radio => .nat 9
  | .range => .nat 10
  | .file => .nat 11
def getInputType : Term → Option InputType
  | .nat 0 => some .text
  | .nat 1 => some .password
  | .nat 2 => some .email
  | .nat 3 => some .number
  | .nat 4 => some .search
  | .nat 5 => some .tel
  | .nat 6 => some .url
  | .nat 7 => some .date
  | .nat 8 => some .checkbox
  | .nat 9 => some .radio
  | .nat 10 => some .range
  | .nat 11 => some .file
  | _ => none
instance : Codec InputType := ⟨putInputType, getInputType, fun a => by cases a <;> rfl⟩

private structure InputRichTextExtras where
  selectionStart : Option Nat := none
  selectionEnd : Option Nat := none
  selectionDirection : SelectionDirection := .none
  setSelectionRange : Option SelectionRange := none
  composition : Option CompositionState := none
  historyEnabled : Bool := false
  deriving DecidableEq

private def InputRichTextExtras.isDefault (r : InputRichTextExtras) : Bool :=
  r == ({} : InputRichTextExtras)

private def putInputRichTextExtrasRaw (r : InputRichTextExtras) : Term :=
  .pair (put r.selectionStart) (.pair (put r.selectionEnd) (.pair (put r.selectionDirection)
    (.pair (put r.setSelectionRange) (.pair (put r.composition) (.pair (put r.historyEnabled) .unit)))))

private def getInputRichTextExtrasRaw : Term → Option InputRichTextExtras
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.pair x5 .unit))))) =>
      pure (fun x0 x1 x2 x3 x4 x5 => (⟨x0,x1,x2,x3,x4,x5⟩ : InputRichTextExtras))
        <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4 <*> get x5
  | _ => none

private theorem getInputRichTextExtrasRaw_put (r : InputRichTextExtras) :
    getInputRichTextExtrasRaw (putInputRichTextExtrasRaw r) = some r := by
  cases r; simp [putInputRichTextExtrasRaw, getInputRichTextExtrasRaw]

private def putInputRichTextTail (r : InputRichTextExtras) : Term :=
  if r.isDefault then .unit else .pair (putInputRichTextExtrasRaw r) .unit

private def getInputRichTextTail : Term → Option InputRichTextExtras
  | .unit => some {}
  | .pair t .unit => do
      let r ← getInputRichTextExtrasRaw t
      if r.isDefault then none else some r
  | _ => none

private theorem getInputRichTextTail_put (r : InputRichTextExtras) :
    getInputRichTextTail (putInputRichTextTail r) = some r := by
  unfold putInputRichTextTail
  by_cases h : r.isDefault = true
  · have heq : r = {} := beq_iff_eq.mp h
    subst heq
    simp [getInputRichTextTail, h]
  · simp [h, getInputRichTextTail, getInputRichTextExtrasRaw_put]

private structure InputExtras where
  inputType : InputType := .text
  checked : Bool := false
  indeterminate : Bool := false
  min : Option String := none
  max : Option String := none
  step : Option String := none
  required : Bool := false
  readOnly : Bool := false
  autoComplete : Option String := none
  name : Option String := none
  form : Option String := none
  richText : InputRichTextExtras := {}
  deriving DecidableEq

private def InputExtras.isDefault (e : InputExtras) : Bool :=
  e == ({} : InputExtras)

private def putInputExtrasRaw (e : InputExtras) : Term :=
  .pair (put e.inputType) (.pair (put e.checked) (.pair (put e.indeterminate)
    (.pair (put e.min) (.pair (put e.max) (.pair (put e.step)
      (.pair (put e.required) (.pair (put e.readOnly)
        (.pair (put e.autoComplete) (.pair (put e.name) (.pair (put e.form) (putInputRichTextTail e.richText)))))))))))

private def getInputExtrasRaw : Term → Option InputExtras
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.pair x5 (.pair x6 (.pair x7 (.pair x8 (.pair x9 (.pair x10 tail)))))))))) =>
      pure (fun x0 x1 x2 x3 x4 x5 x6 x7 x8 x9 x10 rt => (⟨x0,x1,x2,x3,x4,x5,x6,x7,x8,x9,x10,rt⟩ : InputExtras))
        <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4 <*> get x5
        <*> get x6 <*> get x7 <*> get x8 <*> get x9 <*> get x10 <*> getInputRichTextTail tail
  | _ => none

private theorem getInputExtrasRaw_put (e : InputExtras) :
    getInputExtrasRaw (putInputExtrasRaw e) = some e := by
  cases e; simp [putInputExtrasRaw, getInputExtrasRaw, getInputRichTextTail_put]

private def putInputExtrasOpt (e : InputExtras) : Term :=
  if e.isDefault then .none else .some (putInputExtrasRaw e)

private def getInputExtrasOpt : Term → Option InputExtras
  | .none => some {}
  | .some t => do
      let e ← getInputExtrasRaw t
      if e.isDefault then none else some e
  | _ => none

private theorem getInputExtrasOpt_put (e : InputExtras) :
    getInputExtrasOpt (putInputExtrasOpt e) = some e := by
  unfold putInputExtrasOpt
  by_cases h : e.isDefault = true
  · have heq : e = {} := by
      unfold InputExtras.isDefault at h
      exact beq_iff_eq.mp h
    subst heq
    simp [getInputExtrasOpt, h]
  · simp [h, getInputExtrasOpt, getInputExtrasRaw_put]

def putElementInput (a : ElementInput Unit) : Term :=
  let extras : InputExtras :=
    ⟨a.inputType, a.checked, a.indeterminate, a.min, a.max, a.step,
     a.required, a.readOnly, a.autoComplete, a.name, a.form,
     ⟨a.selectionStart, a.selectionEnd, a.selectionDirection,
      a.setSelectionRange, a.composition, a.historyEnabled⟩⟩
  .pair (put a.value) (.pair (put a.field) (.pair (put a.error)
    (.pair (put a.placeholder) (.pair (put a.mode) (.pair (putInputExtrasOpt extras) .unit)))))
def getElementInput : Term → Option (ElementInput Unit)
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.pair x5 .unit))))) =>
      pure (fun x0 x1 x2 x3 x4 (ex : InputExtras) =>
        ({ value := x0, field := x1, error := x2, placeholder := x3, mode := x4,
           inputType := ex.inputType, checked := ex.checked, indeterminate := ex.indeterminate,
           min := ex.min, max := ex.max, step := ex.step, required := ex.required,
           readOnly := ex.readOnly, autoComplete := ex.autoComplete,
           name := ex.name, form := ex.form,
           selectionStart := ex.richText.selectionStart,
           selectionEnd := ex.richText.selectionEnd,
           selectionDirection := ex.richText.selectionDirection,
           setSelectionRange := ex.richText.setSelectionRange,
           composition := ex.richText.composition,
           historyEnabled := ex.richText.historyEnabled } : ElementInput Unit))
        <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4 <*> getInputExtrasOpt x5
  | _ => none
instance : Codec (ElementInput Unit) := ⟨putElementInput, getElementInput, fun a => by
  cases a
  simp [putElementInput, getElementInput, getInputExtrasOpt_put]⟩

def putLinkTarget : LinkTarget → Term
  | .self => .nat 0 | .blank => .nat 1 | .parent => .nat 2 | .top => .nat 3
def getLinkTarget : Term → Option LinkTarget
  | .nat 0 => some .self | .nat 1 => some .blank | .nat 2 => some .parent | .nat 3 => some .top | _ => none
instance : Codec LinkTarget := ⟨putLinkTarget, getLinkTarget, fun a => by cases a <;> rfl⟩

def putLinkProps (a : LinkProps) : Term := .pair (put a.href) (.pair (put a.target) (.pair (put a.rel) .unit))
def getLinkProps : Term → Option LinkProps
  | .pair x0 (.pair x1 (.pair x2 .unit)) => pure (fun x0 x1 x2 => (⟨x0,x1,x2⟩ : LinkProps)) <*> get x0 <*> get x1 <*> get x2
  | _ => none
instance : Codec LinkProps := ⟨putLinkProps, getLinkProps, fun a => by cases a; simp [putLinkProps, getLinkProps]⟩

def putSelectProps (a : SelectProps) : Term :=
  .pair (put a.value) (.pair (put a.name) (.pair (put a.multiple) (.pair (put a.required) (.pair (put a.form) (.pair (put a.error) .unit)))))
def getSelectProps : Term → Option SelectProps
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.pair x5 .unit))))) =>
      pure (fun x0 x1 x2 x3 x4 x5 => (⟨x0,x1,x2,x3,x4,x5⟩ : SelectProps)) <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4 <*> get x5
  | _ => none
instance : Codec SelectProps := ⟨putSelectProps, getSelectProps, fun a => by cases a; simp [putSelectProps, getSelectProps]⟩

def putOptionProps (a : OptionProps) : Term := .pair (put a.value) (.pair (put a.selected) (.pair (put a.disabled) .unit))
def getOptionProps : Term → Option OptionProps
  | .pair x0 (.pair x1 (.pair x2 .unit)) => pure (fun x0 x1 x2 => (⟨x0,x1,x2⟩ : OptionProps)) <*> get x0 <*> get x1 <*> get x2
  | _ => none
instance : Codec OptionProps := ⟨putOptionProps, getOptionProps, fun a => by cases a; simp [putOptionProps, getOptionProps]⟩

def putOptGroupProps (a : OptGroupProps) : Term := .pair (put a.label) (.pair (put a.disabled) .unit)
def getOptGroupProps : Term → Option OptGroupProps
  | .pair x0 (.pair x1 .unit) => pure (fun x0 x1 => (⟨x0,x1⟩ : OptGroupProps)) <*> get x0 <*> get x1
  | _ => none
instance : Codec OptGroupProps := ⟨putOptGroupProps, getOptGroupProps, fun a => by cases a; simp [putOptGroupProps, getOptGroupProps]⟩

def putLabelProps (a : LabelProps) : Term := .pair (put a.htmlFor) .unit
def getLabelProps : Term → Option LabelProps
  | .pair x0 .unit => pure (fun x0 => (⟨x0⟩ : LabelProps)) <*> get x0
  | _ => none
instance : Codec LabelProps := ⟨putLabelProps, getLabelProps, fun a => by cases a; simp [putLabelProps, getLabelProps]⟩

def putFormProps (a : FormProps) : Term := .pair (put a.noValidate) (.pair (put a.valid) .unit)
def getFormProps : Term → Option FormProps
  | .pair x0 (.pair x1 .unit) => pure (fun x0 x1 => (⟨x0,x1⟩ : FormProps)) <*> get x0 <*> get x1
  | _ => none
instance : Codec FormProps := ⟨putFormProps, getFormProps, fun a => by cases a; simp [putFormProps, getFormProps]⟩

def putDialogProps (a : DialogProps) : Term := .pair (put a.isOpen) (.pair (put a.modal) .unit)
def getDialogProps : Term → Option DialogProps
  | .pair x0 (.pair x1 .unit) => pure (fun x0 x1 => (⟨x0,x1⟩ : DialogProps)) <*> get x0 <*> get x1
  | _ => none
instance : Codec DialogProps := ⟨putDialogProps, getDialogProps, fun a => by cases a; simp [putDialogProps, getDialogProps]⟩

def putAriaRole (r : AriaRole) : Term := .nat r.toNat
def getAriaRole : Term → Option AriaRole
  | .nat n => AriaRole.fromNat? n
  | _ => none
instance : Codec AriaRole := ⟨putAriaRole, getAriaRole, fun a => by simp [putAriaRole, getAriaRole]⟩

def putAriaLive (v : AriaLive) : Term := .nat v.toNat
def getAriaLive : Term → Option AriaLive
  | .nat n => AriaLive.fromNat? n
  | _ => none
instance : Codec AriaLive := ⟨putAriaLive, getAriaLive, fun a => by simp [putAriaLive, getAriaLive]⟩

def putAriaCurrent (v : AriaCurrent) : Term := .nat v.toNat
def getAriaCurrent : Term → Option AriaCurrent
  | .nat n => AriaCurrent.fromNat? n
  | _ => none
instance : Codec AriaCurrent := ⟨putAriaCurrent, getAriaCurrent, fun a => by simp [putAriaCurrent, getAriaCurrent]⟩

def putAriaTriState (v : AriaTriState) : Term := .nat v.toNat
def getAriaTriState : Term → Option AriaTriState
  | .nat n => AriaTriState.fromNat? n
  | _ => none
instance : Codec AriaTriState := ⟨putAriaTriState, getAriaTriState, fun a => by simp [putAriaTriState, getAriaTriState]⟩

def putFocusCommand : FocusCommand → Term
  | .focus id => .ctor 6 0 (put id)
  | .blur id => .ctor 6 1 (put id)
def getFocusCommand : Term → Option FocusCommand
  | .ctor 6 0 id => FocusCommand.focus <$> get id
  | .ctor 6 1 id => FocusCommand.blur <$> get id
  | _ => none
instance : Codec FocusCommand := ⟨putFocusCommand, getFocusCommand, fun a => by cases a <;> simp [putFocusCommand, getFocusCommand]⟩

def putA11yPropsRaw (a : A11yProps) : Term :=
  .pair (put a.id) (.pair (put a.role) (.pair (put a.tabIndex)
    (.pair (put a.ariaLabel) (.pair (put a.ariaLabelledBy) (.pair (put a.ariaDescribedBy)
      (.pair (put a.ariaExpanded) (.pair (put a.ariaSelected) (.pair (put a.ariaChecked)
        (.pair (put a.ariaPressed) (.pair (put a.ariaDisabled) (.pair (put a.ariaHidden)
          (.pair (put a.ariaLive) (.pair (put a.ariaModal) (.pair (put a.ariaControls)
            (.pair (put a.ariaCurrent) (.pair (put a.focusCommand) .unit))))))))))))))))

def getA11yPropsRaw : Term → Option A11yProps
  | .pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.pair x5 (.pair x6 (.pair x7
      (.pair x8 (.pair x9 (.pair x10 (.pair x11 (.pair x12 (.pair x13 (.pair x14
        (.pair x15 (.pair x16 .unit)))))))))))))))) =>
      pure (fun x0 x1 x2 x3 x4 x5 x6 x7 x8 x9 x10 x11 x12 x13 x14 x15 x16 =>
        (⟨x0,x1,x2,x3,x4,x5,x6,x7,x8,x9,x10,x11,x12,x13,x14,x15,x16⟩ : A11yProps))
        <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4 <*> get x5 <*> get x6 <*> get x7
        <*> get x8 <*> get x9 <*> get x10 <*> get x11 <*> get x12 <*> get x13 <*> get x14
        <*> get x15 <*> get x16
  | _ => none

theorem getA11yPropsRaw_put (a : A11yProps) : getA11yPropsRaw (putA11yPropsRaw a) = some a := by
  cases a; simp [putA11yPropsRaw, getA11yPropsRaw]

def putA11yProps (a : A11yProps) : Term :=
  if a.isEmpty then .none else .some (putA11yPropsRaw a)

def getA11yProps : Term → Option A11yProps
  | .none => some {}
  | .some t => do
      let a ← getA11yPropsRaw t
      if a.isEmpty then none else some a
  | _ => none

instance : Codec A11yProps := ⟨putA11yProps, getA11yProps, fun a => by
  unfold putA11yProps
  by_cases h : a.isEmpty = true
  · have heq : a = {} := by
      unfold A11yProps.isEmpty at h
      exact beq_iff_eq.mp h
    subst heq
    simp [getA11yProps, h]
  · simp [h, getA11yProps, getA11yPropsRaw_put]⟩

def putPresentation (a : Presentation) : Term := .pair (put a.className) (.pair (put a.styleVars) (.pair (put a.dataAttrs) (.unit)))
def getPresentation : Term → Option (Presentation)
  | .pair (x0) (.pair (x1) (.pair (x2) (.unit))) => pure (fun x0 x1 x2 => (⟨x0,x1,x2⟩ : Presentation))  <*> get x0 <*> get x1 <*> get x2
  | _ => none
instance : Codec (Presentation) := ⟨putPresentation, getPresentation, fun a => by cases a; simp [putPresentation, getPresentation]⟩
def putDragSourceId (a : DragSourceId) : Term := put a.value
def getDragSourceId (t : Term) : Option DragSourceId := DragSourceId.mk <$> get t
instance : Codec DragSourceId := ⟨putDragSourceId, getDragSourceId, fun a => by cases a; simp [putDragSourceId,getDragSourceId]⟩
def putDropZoneId (a : DropZoneId) : Term := put a.value
def getDropZoneId (t : Term) : Option DropZoneId := DropZoneId.mk <$> get t
instance : Codec DropZoneId := ⟨putDropZoneId, getDropZoneId, fun a => by cases a; simp [putDropZoneId,getDropZoneId]⟩
def putValueWrite : ValueWrite → Term
  | .preserve => .ctor 5 0 .unit
  | .write value => .ctor 5 1 (put value)
def getValueWrite : Term → Option ValueWrite
  | .ctor 5 0 .unit => some .preserve
  | .ctor 5 1 value => ValueWrite.write <$> get value
  | _ => none
instance : Codec ValueWrite := ⟨putValueWrite, getValueWrite, fun a => by cases a <;> simp [putValueWrite, getValueWrite]⟩
@[simp] theorem valueWrite_roundtrip (p : ValueWrite) : getValueWrite (putValueWrite p) = some p := inverse p
theorem valueWrite_exact (t : Term) (p : ValueWrite) (h : getValueWrite t = some p) :
    putValueWrite p = t := by
  unfold getValueWrite at h
  split at h
  · cases h; rfl
  · rename_i value
    change (ValueWrite.write <$> getString value) = some p at h
    cases value <;> simp [getString] at h
    cases h; rfl
  · contradiction
def putContent : ElementContent Unit → Term
  | .container tag => .ctor 3 0 (put tag)
  | .button => .ctor 3 1 .unit
  | .input p => .ctor 3 2 (put p)
  | .image p => .ctor 3 3 (put p)
  | .svg p => .ctor 3 4 (put p)
  | .nativeView p => .ctor 3 5 (put p)
  | .text tag value => .ctor 3 6 (.pair (put tag) (put value))
  | .link p => .ctor 3 7 (put p)
  | .select p => .ctor 3 8 (put p)
  | .option p => .ctor 3 9 (put p)
  | .optgroup p => .ctor 3 10 (put p)
  | .label p => .ctor 3 11 (put p)
  | .form p => .ctor 3 12 (put p)
  | .dialog p => .ctor 3 13 (put p)
  | .hr => .ctor 3 14 .unit
def getContent : Term → Option (ElementContent Unit)
  | .ctor 3 0 tag => ElementContent.container <$> get tag
  | .ctor 3 1 .unit => some .button
  | .ctor 3 2 p => ElementContent.input <$> get p
  | .ctor 3 3 p => ElementContent.image <$> get p
  | .ctor 3 4 p => ElementContent.svg <$> get p
  | .ctor 3 5 p => ElementContent.nativeView <$> get p
  | .ctor 3 6 (.pair tag value) => ElementContent.text <$> get tag <*> get value
  | .ctor 3 7 p => ElementContent.link <$> get p
  | .ctor 3 8 p => ElementContent.select <$> get p
  | .ctor 3 9 p => ElementContent.option <$> get p
  | .ctor 3 10 p => ElementContent.optgroup <$> get p
  | .ctor 3 11 p => ElementContent.label <$> get p
  | .ctor 3 12 p => ElementContent.form <$> get p
  | .ctor 3 13 p => ElementContent.dialog <$> get p
  | .ctor 3 14 .unit => some .hr
  | _ => none
instance : Codec (ElementContent Unit) := ⟨putContent, getContent, fun a => by
  cases a <;> simp [putContent, getContent]
⟩
private structure PropsExtras where
  eventPolicies : List EventBindingPolicy := []
  nodeRef : Option NodeRef := none
  lifecycle : Option LifecycleHooks := none
  deriving DecidableEq

private def PropsExtras.isDefault (e : PropsExtras) : Bool :=
  e == ({} : PropsExtras)

private def putPropsExtrasRaw (e : PropsExtras) : Term :=
  .pair (put e.eventPolicies) (.pair (put e.nodeRef) (.pair (put e.lifecycle) .unit))

private def getPropsExtrasRaw : Term → Option PropsExtras
  | .pair x0 (.pair x1 (.pair x2 .unit)) =>
      pure (fun x0 x1 x2 => (⟨x0,x1,x2⟩ : PropsExtras)) <*> get x0 <*> get x1 <*> get x2
  | _ => none

private theorem getPropsExtrasRaw_put (e : PropsExtras) :
    getPropsExtrasRaw (putPropsExtrasRaw e) = some e := by
  cases e; simp [putPropsExtrasRaw, getPropsExtrasRaw]

private def putPropsExtrasTail (e : PropsExtras) : Term :=
  if e.isDefault then .unit else .pair (putPropsExtrasRaw e) .unit

private def getPropsExtrasTail : Term → Option PropsExtras
  | .unit => some {}
  | .pair t .unit => do
      let e ← getPropsExtrasRaw t
      if e.isDefault then none else some e
  | _ => none

private theorem getPropsExtrasTail_put (e : PropsExtras) :
    getPropsExtrasTail (putPropsExtrasTail e) = some e := by
  unfold putPropsExtrasTail
  by_cases h : e.isDefault = true
  · have heq : e = {} := beq_iff_eq.mp h
    subst heq
    simp [getPropsExtrasTail, h]
  · simp [h, getPropsExtrasTail, getPropsExtrasRaw_put]

def putCompleteProps (a : ElementProps Unit Unit) : Term :=
  let extras : PropsExtras := ⟨a.eventPolicies, a.nodeRef, a.lifecycle⟩
  .ctor 4 0 (.pair (put a.content) (.pair (put a.label) (.pair (put a.enabled)
    (.pair (put a.bindings) (.pair (put a.router) (.pair (put a.flip)
      (.pair (put a.presentation) (.pair (put a.draggable) (.pair (put a.dropZone)
        (.pair (put a.a11y) (putPropsExtrasTail extras)))))))))))
def getCompleteProps : Term → Option (ElementProps Unit Unit)
  | .ctor 4 0 (.pair x0 (.pair x1 (.pair x2 (.pair x3 (.pair x4 (.pair x5 (.pair x6 (.pair x7 (.pair x8 (.pair x9 tail)))))))))) =>
      pure (fun x0 x1 x2 x3 x4 x5 x6 x7 x8 x9 (ex : PropsExtras) =>
        (⟨x0,x1,x2,x3,x4,x5,x6,x7,x8,x9,ex.eventPolicies,ex.nodeRef,ex.lifecycle⟩ : ElementProps Unit Unit))
        <*> get x0 <*> get x1 <*> get x2 <*> get x3 <*> get x4 <*> get x5 <*> get x6 <*> get x7 <*> get x8 <*> get x9 <*> getPropsExtrasTail tail
  | _ => none
instance : Codec (ElementProps Unit Unit) := ⟨putCompleteProps, getCompleteProps, fun a => by
  cases a
  simp [putCompleteProps, getCompleteProps, getPropsExtrasTail_put]⟩
abbrev toTerm := putCompleteProps
abbrev fromTerm := getCompleteProps
@[simp] theorem props_roundtrip (p : ElementProps Unit Unit) : fromTerm (toTerm p) = some p := inverse p


instance (k : ElementEventKind) : Codec (ElementEventData k) := by
  cases k <;> dsimp [ElementEventData] <;> infer_instance

/-- Event payloads retain the kind-dependent core type. -/
def eventToTerm (e : ElementEvent) : Term :=
  match e with
  | ⟨.click, p⟩ => .ctor 2 0 (put p)
  | ⟨.pointerDown, p⟩ => .ctor 2 1 (put p)
  | ⟨.pointerMove, p⟩ => .ctor 2 2 (put p)
  | ⟨.pointerUp, p⟩ => .ctor 2 3 (put p)
  | ⟨.pointerCancel, p⟩ => .ctor 2 4 (put p)
  | ⟨.keyDown, p⟩ => .ctor 2 5 (put p)
  | ⟨.keyUp, p⟩ => .ctor 2 6 (put p)
  | ⟨.focus, p⟩ => .ctor 2 7 (put p)
  | ⟨.blur, p⟩ => .ctor 2 8 (put p)
  | ⟨.scroll, p⟩ => .ctor 2 9 (put p)
  | ⟨.touchStart, p⟩ => .ctor 2 10 (put p)
  | ⟨.touchMove, p⟩ => .ctor 2 11 (put p)
  | ⟨.touchEnd, p⟩ => .ctor 2 12 (put p)
  | ⟨.touchCancel, p⟩ => .ctor 2 13 (put p)
  | ⟨.pan, p⟩ => .ctor 2 14 (put p)
  | ⟨.pinch, p⟩ => .ctor 2 15 (put p)
  | ⟨.swipe, p⟩ => .ctor 2 16 (put p)
  | ⟨.change, p⟩ => .ctor 2 17 (put p)
  | ⟨.submit, p⟩ => .ctor 2 18 (put p)
  | ⟨.close, p⟩ => .ctor 2 19 (put p)
  | ⟨.pointerEnter, p⟩ => .ctor 2 20 (put p)
  | ⟨.pointerLeave, p⟩ => .ctor 2 21 (put p)
  | ⟨.wheel, p⟩ => .ctor 2 22 (put p)
  | ⟨.doubleClick, p⟩ => .ctor 2 23 (put p)
  | ⟨.contextMenu, p⟩ => .ctor 2 24 (put p)
  | ⟨.longPress, p⟩ => .ctor 2 25 (put p)
  | ⟨.beforeInput, p⟩ => .ctor 2 26 (put p)
def eventFromTerm : Term → Option ElementEvent
  | .ctor 2 0 p => (fun v => ⟨.click, v⟩) <$> get p
  | .ctor 2 1 p => (fun v => ⟨.pointerDown, v⟩) <$> get p
  | .ctor 2 2 p => (fun v => ⟨.pointerMove, v⟩) <$> get p
  | .ctor 2 3 p => (fun v => ⟨.pointerUp, v⟩) <$> get p
  | .ctor 2 4 p => (fun v => ⟨.pointerCancel, v⟩) <$> get p
  | .ctor 2 5 p => (fun v => ⟨.keyDown, v⟩) <$> get p
  | .ctor 2 6 p => (fun v => ⟨.keyUp, v⟩) <$> get p
  | .ctor 2 7 p => (fun v => ⟨.focus, v⟩) <$> get p
  | .ctor 2 8 p => (fun v => ⟨.blur, v⟩) <$> get p
  | .ctor 2 9 p => (fun v => ⟨.scroll, v⟩) <$> get p
  | .ctor 2 10 p => (fun v => ⟨.touchStart, v⟩) <$> get p
  | .ctor 2 11 p => (fun v => ⟨.touchMove, v⟩) <$> get p
  | .ctor 2 12 p => (fun v => ⟨.touchEnd, v⟩) <$> get p
  | .ctor 2 13 p => (fun v => ⟨.touchCancel, v⟩) <$> get p
  | .ctor 2 14 p => (fun v => ⟨.pan, v⟩) <$> get p
  | .ctor 2 15 p => (fun v => ⟨.pinch, v⟩) <$> get p
  | .ctor 2 16 p => (fun v => ⟨.swipe, v⟩) <$> get p
  | .ctor 2 17 p => (fun v => ⟨.change, v⟩) <$> get p
  | .ctor 2 18 p => (fun v => ⟨.submit, v⟩) <$> get p
  | .ctor 2 19 p => (fun v => ⟨.close, v⟩) <$> get p
  | .ctor 2 20 p => (fun v => ⟨.pointerEnter, v⟩) <$> get p
  | .ctor 2 21 p => (fun v => ⟨.pointerLeave, v⟩) <$> get p
  | .ctor 2 22 p => (fun v => ⟨.wheel, v⟩) <$> get p
  | .ctor 2 23 p => (fun v => ⟨.doubleClick, v⟩) <$> get p
  | .ctor 2 24 p => (fun v => ⟨.contextMenu, v⟩) <$> get p
  | .ctor 2 25 p => (fun v => ⟨.longPress, v⟩) <$> get p
  | .ctor 2 26 p => (fun v => ⟨.beforeInput, v⟩) <$> get p
  | _ => none
@[simp] theorem event_roundtrip (e : ElementEvent) : eventFromTerm (eventToTerm e) = some e := by
  rcases e with ⟨k, p⟩
  cases k <;> simp [eventToTerm, eventFromTerm]
/-- Accept only the canonical structural encoding at the wire boundary. -/
def parseProps (t : Term) : Option (ElementProps Unit Unit) := do
  let p ← fromTerm t
  if toTerm p = t then some p else none
def parseEvent (t : Term) : Option ElementEvent := do
  let e ← eventFromTerm t
  if eventToTerm e = t then some e else none
@[simp] theorem parseProps_roundtrip (p : ElementProps Unit Unit) :
    parseProps (toTerm p) = some p := by simp [parseProps]
@[simp] theorem parseEvent_roundtrip (e : ElementEvent) :
    parseEvent (eventToTerm e) = some e := by simp [parseEvent]
theorem parseProps_exact (t : Term) (p : ElementProps Unit Unit)
    (h : parseProps t = some p) : toTerm p = t := by
  unfold parseProps at h
  cases hd : fromTerm t with
  | none => simp [hd] at h
  | some q =>
    simp only [hd, bind, Option.bind_some] at h
    split at h <;> simp_all
theorem parseEvent_exact (t : Term) (e : ElementEvent)
    (h : parseEvent t = some e) : eventToTerm e = t := by
  unfold parseEvent at h
  cases hd : eventFromTerm t with
  | none => simp [hd] at h
  | some q =>
    simp only [hd, bind, Option.bind_some] at h
    split at h <;> simp_all
end Lakeport.Web.ElementWire.Structural
