import LakeportDataCodec.Code
namespace Lakeport.DataCodec
open Lakeport.Signals

def handleBytes (h : RawHandle) : Bytes :=
  natBytes h.graphEpoch ++ natBytes h.moduleEpoch ++ natBytes h.namespaceId ++
  natBytes h.owner ++ natBytes h.index ++ natBytes h.generation ++ codeBytes h.outputCode

def handleInto (h : RawHandle) (tail : Bytes) : Bytes :=
  natBytes h.graphEpoch ++ (natBytes h.moduleEpoch ++ (natBytes h.namespaceId ++
  (natBytes h.owner ++ (natBytes h.index ++ (natBytes h.generation ++ codeInto h.outputCode tail)))))
theorem handle_into (h : RawHandle) (tail : Bytes) : handleInto h tail = handleBytes h ++ tail := by
  simp [handleInto,handleBytes,code_into,List.append_assoc]

def handleSize (h : RawHandle) : Nat :=
  24 + natWidth h.graphEpoch + natWidth h.moduleEpoch + natWidth h.namespaceId +
    natWidth h.owner + natWidth h.index + natWidth h.generation + codeSize h.outputCode

def handleWidth (h : RawHandle) : Nat :=
  max (natWidth h.graphEpoch) (max (natWidth h.moduleEpoch) (max (natWidth h.namespaceId)
    (max (natWidth h.owner) (max (natWidth h.index) (max (natWidth h.generation) (codeWidth h.outputCode))))))

def readHandle (depth width : Nat) (input : Cursor) : Except Error (RawHandle × Cursor) := do
  let (graphEpoch,s1) ← readNat width input
  let (moduleEpoch,s2) ← readNat width s1
  let (namespaceId,s3) ← readNat width s2
  let (owner,s4) ← readNat width s3
  let (index,s5) ← readNat width s4
  let (generation,s6) ← readNat width s5
  let (outputCode,tail) ← readCode depth width s6
  pure (⟨graphEpoch,moduleEpoch,namespaceId,owner,index,generation,outputCode⟩,tail)

theorem handle_size (h : RawHandle) : (handleBytes h).length = handleSize h := by
  simp [handleBytes,handleSize,nat_size,code_size,Nat.add_assoc,Nat.add_left_comm,Nat.add_comm] <;> omega
theorem handle_width_size (h : RawHandle) : handleWidth h ≤ handleSize h := by
  have c := code_width_size h.outputCode
  simp only [handleWidth,handleSize]
  omega

theorem handle_roundtrip (h : RawHandle) (depth width : Nat) (tail : Cursor)
    (deep : codeDepth h.outputCode ≤ depth) (wide : handleWidth h ≤ width) (range : handleWidth h < 2^32) :
    readHandle depth width (prepend (handleBytes h) tail) = .ok (h,tail) := by
  have wg : natWidth h.graphEpoch ≤ width := by unfold handleWidth at wide; omega
  have wm : natWidth h.moduleEpoch ≤ width := by unfold handleWidth at wide; omega
  have wn : natWidth h.namespaceId ≤ width := by unfold handleWidth at wide; omega
  have wo : natWidth h.owner ≤ width := by unfold handleWidth at wide; omega
  have wi : natWidth h.index ≤ width := by unfold handleWidth at wide; omega
  have we : natWidth h.generation ≤ width := by unfold handleWidth at wide; omega
  have wc : codeWidth h.outputCode ≤ width := by unfold handleWidth at wide; omega
  have rg : natWidth h.graphEpoch < 2^32 := by unfold handleWidth at range; omega
  have rm : natWidth h.moduleEpoch < 2^32 := by unfold handleWidth at range; omega
  have rn : natWidth h.namespaceId < 2^32 := by unfold handleWidth at range; omega
  have ro : natWidth h.owner < 2^32 := by unfold handleWidth at range; omega
  have ri : natWidth h.index < 2^32 := by unfold handleWidth at range; omega
  have re : natWidth h.generation < 2^32 := by unfold handleWidth at range; omega
  have rc : codeWidth h.outputCode < 2^32 := by unfold handleWidth at range; omega
  simp only [handleBytes,prepend_append,readHandle,nat_roundtrip _ _ width rg wg,
    nat_roundtrip _ _ width rm wm,nat_roundtrip _ _ width rn wn,nat_roundtrip _ _ width ro wo,
    nat_roundtrip _ _ width ri wi,nat_roundtrip _ _ width re we,code_roundtrip _ depth width _ deep wc rc,
    except_ok_bind,except_ok_map,except_pure_value,Except.bind,pure,Except.pure]

theorem handle_converse (depth width : Nat) (input tail : Cursor) (h : RawHandle)
    (done : readHandle depth width input = .ok (h,tail)) :
    codeDepth h.outputCode ≤ depth ∧ handleWidth h ≤ width ∧ handleWidth h < 2^32 ∧
      input = prepend (handleBytes h) tail := by
  unfold readHandle at done
  obtain ⟨⟨g,s1⟩,pg,more⟩ := (except_bind_ok _ _ _).mp done
  obtain ⟨⟨m,s2⟩,pm,more⟩ := (except_bind_ok _ _ _).mp more
  obtain ⟨⟨n,s3⟩,pn,more⟩ := (except_bind_ok _ _ _).mp more
  obtain ⟨⟨o,s4⟩,po,more⟩ := (except_bind_ok _ _ _).mp more
  obtain ⟨⟨i,s5⟩,pi,more⟩ := (except_bind_ok _ _ _).mp more
  obtain ⟨⟨e,s6⟩,pe,more⟩ := (except_bind_ok _ _ _).mp more
  obtain ⟨⟨c,finish⟩,pc,ret⟩ := (except_bind_ok _ _ _).mp more
  cases ret
  obtain ⟨rg,wg,ig⟩ := nat_converse width input s1 g pg
  obtain ⟨rm,wm,im⟩ := nat_converse width s1 s2 m pm
  obtain ⟨rn,wn,inn⟩ := nat_converse width s2 s3 n pn
  obtain ⟨ro,wo,io⟩ := nat_converse width s3 s4 o po
  obtain ⟨ri,wi,ii⟩ := nat_converse width s4 s5 i pi
  obtain ⟨re,we,ie⟩ := nat_converse width s5 s6 e pe
  obtain ⟨dc,wc,rc,ic⟩ := code_converse depth width s6 tail c pc
  refine ⟨dc,?_,?_,?_⟩
  · simp only [handleWidth]; omega
  · simp only [handleWidth]; omega
  · rw [ig,im,inn,io,ii,ie,ic]
    simp only [← prepend_append,handleBytes,List.append_assoc]
end Lakeport.DataCodec
