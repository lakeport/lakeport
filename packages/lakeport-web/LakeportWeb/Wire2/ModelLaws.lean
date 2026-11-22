import LakeportWeb.Wire2.ModelReject
namespace Lakeport.Web.Wire2.Model
open Lakeport Host Host.Protocol Host.Renderer

theorem narrow_exact (value : Nat) (word : UInt32) (done : narrow value = .ok word) : word.toNat = value := by
  unfold narrow at done
  split at done
  · rename_i range
    cases done
    exact Wire.Raw.nat_toUInt32_round value range
  · contradiction

theorem narrow_word (word : UInt32) : narrow word.toNat = .ok word := by
  simp only [narrow,if_pos (UInt32.toNat_lt word),Nat.toUInt32,UInt32.ofNat_toNat]

theorem narrow_outOfRange (value : Nat) (range : 2^32 ≤ value) : narrow value = .error .outOfRange := by
  simp [narrow,show ¬value < 2^32 by omega]

def wideOldLive (value : Reply2.Structural.OldLive) : Signals.RawHandle :=
  ⟨value.graphEpoch.toNat,value.moduleEpoch.toNat,value.namespaceId.toNat,value.owner.toNat,
    value.index.toNat,value.generation.toNat,value.outputCode⟩

theorem oldLive_exact (value : Signals.RawHandle) (image : Reply2.Structural.OldLive)
    (done : oldLive value = .ok image) : wideOldLive image = value := by
  unfold oldLive at done
  obtain ⟨graph,hgraph,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
  obtain ⟨module,hmodule,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨namespaceId,hnamespace,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨owner,howner,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨index,hindex,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨generation,hgeneration,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  obtain ⟨length,hlength,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
  change Except.ok (Reply2.Structural.OldLive.mk graph module namespaceId owner index generation value.outputCode) = .ok image at finished
  cases finished
  unfold wideOldLive
  rw [narrow_exact _ _ hgraph,narrow_exact _ _ hmodule,narrow_exact _ _ hnamespace,
    narrow_exact _ _ howner,narrow_exact _ _ hindex,narrow_exact _ _ hgeneration]

theorem snapshot_invalid_count (value : Session2.Snapshot)
    (invalid : value.binding.count ≠ value.images.length) : snapshot value = .error .invalidSnapshot := by
  simp [snapshot,invalid]

theorem snapshot_invalid_sum (value : Session2.Snapshot)
    (validCount : value.binding.count = value.images.length)
    (invalid : value.binding.imageBytes ≠ Snapshot.byteTotal value.images) :
    snapshot value = .error .invalidSnapshot := by
  simp [snapshot,validCount,invalid]

theorem requestDecode_total_on_decode_error (bytes : Wire.Raw.Bytes) (error : Request2.Error)
    (done : Request2.decode bytes = .error error) : ∃ reason, requestDecode error = some reason := by
  cases error with
  | raw reason => cases reason <;> exact ⟨_,rfl⟩
  | invalidSchema => exact ⟨_,rfl⟩
  | invalidRecord => exact ⟨_,rfl⟩
  | invalidKind => exact ⟨_,rfl⟩
  | invalidOrigin => exact ⟨_,rfl⟩
  | reservedWord => exact ⟨_,rfl⟩
  | pack reason => cases reason with
    | outOfRange => exact False.elim (Request2.decode_not_outOfRange bytes done)
    | wrongCount => exact ⟨_,rfl⟩
    | nonzeroPadding => exact ⟨_,rfl⟩
end Lakeport.Web.Wire2.Model
