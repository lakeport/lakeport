import LakeportWeb.Wire2.ReplyDecode
namespace Lakeport.Web.Wire2.CodecSupport
open Lakeport.DataCodec

theorem mapM_roundtrip (forward : α → Except ε β) (reverse : β → Except δ α)
    (one : ∀ value image, forward value = .ok image → reverse image = .ok value)
    (values : List α) (images : List β) (done : values.mapM forward = .ok images) :
    images.mapM reverse = .ok values := by
  induction values generalizing images with
  | nil => change Except.ok [] = Except.ok images at done; cases done; rfl
  | cons value values ih =>
      simp only [List.mapM_cons] at done
      obtain ⟨image,first,more⟩ := (except_bind_ok _ _ _).mp done
      obtain ⟨tail,rest,finished⟩ := (except_bind_ok _ _ _).mp more
      change Except.ok (image::tail) = Except.ok images at finished
      cases finished
      simp [List.mapM_cons,one value image first,ih tail rest]

theorem mapM_length (forward : α → Except ε β) (values : List α) (images : List β)
    (done : values.mapM forward = .ok images) : images.length = values.length := by
  induction values generalizing images with
  | nil => change Except.ok [] = Except.ok images at done; cases done; rfl
  | cons value values ih =>
      simp only [List.mapM_cons] at done
      obtain ⟨image,first,more⟩ := (except_bind_ok _ _ _).mp done
      obtain ⟨tail,rest,finished⟩ := (except_bind_ok _ _ _).mp more
      change Except.ok (image::tail) = Except.ok images at finished
      cases finished
      simpa using ih tail rest

/-- Pointwise exact sizes composed through the actual ordered mapM. -/
theorem mapM_size (forward : α → Except ε β) (left : α → Nat) (right : β → Nat)
    (one : ∀ value image, forward value = .ok image → right image = left value)
    (values : List α) (images : List β) (done : values.mapM forward = .ok images) :
    (images.map right).sum = (values.map left).sum := by
  induction values generalizing images with
  | nil => change Except.ok [] = Except.ok images at done; cases done; rfl
  | cons value values ih =>
      simp only [List.mapM_cons] at done
      obtain ⟨image,first,more⟩ := (except_bind_ok _ _ _).mp done
      obtain ⟨tail,rest,finished⟩ := (except_bind_ok _ _ _).mp more
      change Except.ok (image::tail) = Except.ok images at finished
      cases finished
      simp [one value image first,ih tail rest]
end Lakeport.Web.Wire2.CodecSupport
