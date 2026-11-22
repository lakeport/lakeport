import LakeportWeb.Session2.Types
namespace Lakeport.Web.Session2
open Signals DataCodec

def Images (image : C → Except ε Bytes) : List C → List Bytes → Prop
  | [], [] => True
  | term::terms, bytes::rest => image term = .ok bytes ∧ Images image terms rest
  | _, _ => False

theorem items_sound (image : C → Except ε Bytes) (cap : Nat) (terms : List C)
    (used index : Nat) (bytes : List Bytes) (bounded : used ≤ cap)
    (done : encodeItems image cap index used terms = .ok bytes) :
    Images image terms bytes ∧ used + Producer.CommandBytes.byteTotal bytes ≤ cap := by
  induction terms generalizing used index bytes with
  | nil => cases done; exact ⟨True.intro, by simp [Producer.CommandBytes.byteTotal]; omega⟩
  | cons term terms ih =>
      simp only [encodeItems] at done
      obtain ⟨b, encoded, more⟩ := (except_bind_ok _ _ _).mp done
      have checked := (Producer.CommandBytes.map_error_success _ _ _).mp encoded
      split at more
      · contradiction
      · rename_i within
        obtain ⟨rest, tailDone, finished⟩ := (except_bind_ok _ _ _).mp more
        have exactBytes : b::rest = bytes := Except.ok.inj finished
        rw [← exactBytes]
        have law := ih (used+b.length) (index+1) rest (by omega) tailDone
        exact ⟨⟨checked, law.1⟩, by simp only [Producer.CommandBytes.byteTotal]; omega⟩

theorem batch_images (image : C → Except ε Bytes)
    (bounds : Producer.CommandBytes.BatchBounds) (terms : List C) (bytes : List Bytes)
    (done : encodeBatch image bounds terms = .ok bytes) : Images image terms bytes := by
  unfold encodeBatch at done
  split at done
  · contradiction
  · exact (items_sound image bounds.maxTotalBytes terms 0 0 bytes (Nat.zero_le _) done).1

theorem images_encodable (image : C → Except ε Bytes) (terms : List C) (bytes : List Bytes)
    (related : Images image terms bytes) : ∀ term ∈ terms, ∃ b, image term = .ok b := by
  induction terms generalizing bytes with
  | nil => simp
  | cons term terms ih =>
      cases bytes with
      | nil => contradiction
      | cons b bs =>
          intro t member
          rcases List.mem_cons.mp member with same | tail
          · subst t; exact ⟨b, related.1⟩
          · exact ih bs related.2 t tail

def commonItems (image : C → Except ε Bytes) (index : Nat) : List C → Except (BatchFailure ε) (List Bytes)
  | [] => .ok []
  | term::terms => do
      let bytes ← (image term).mapError (BatchFailure.command index)
      let rest ← commonItems image (index+1) terms
      pure (bytes::rest)

def commonImages (image : C → Except ε Bytes) (terms : List C) : Except (BatchFailure ε) (List Bytes) :=
  commonItems image 0 terms

theorem commonItems_images (image : C → Except ε Bytes) (terms : List C) (bytes : List Bytes)
    (related : Images image terms bytes) (index : Nat) : commonItems image index terms = .ok bytes := by
  induction terms generalizing bytes index with
  | nil => cases bytes <;> simp_all [Images, commonItems]
  | cons term terms ih =>
      cases bytes with
      | nil => contradiction
      | cons b bs =>
          have rest := ih bs related.2 (index+1)
          simp [commonItems, related.1, Except.mapError, rest]

theorem commonImages_images (image : C → Except ε Bytes) (terms : List C) (bytes : List Bytes)
    (related : Images image terms bytes) : commonImages image terms = .ok bytes :=
  commonItems_images image terms bytes related 0

theorem commonItems_sound (image : C → Except ε Bytes) (terms : List C) (bytes : List Bytes)
    (index : Nat) (done : commonItems image index terms = .ok bytes) : Images image terms bytes := by
  induction terms generalizing index bytes with
  | nil => cases done; trivial
  | cons term terms ih =>
      simp only [commonItems] at done
      obtain ⟨b,encoded,more⟩ := (except_bind_ok _ _ _).mp done
      have checked := (Producer.CommandBytes.map_error_success _ _ _).mp encoded
      obtain ⟨rest,tail,finished⟩ := (except_bind_ok _ _ _).mp more
      have same : b::rest = bytes := Except.ok.inj finished
      rw [← same]
      exact ⟨checked,ih rest (index+1) tail⟩

theorem commonImages_sound (image : C → Except ε Bytes) (terms : List C) (bytes : List Bytes)
    (done : commonImages image terms = .ok bytes) : Images image terms bytes :=
  commonItems_sound image terms bytes 0 done

theorem images_count (image : C → Except ε Bytes) (terms : List C) (bytes : List Bytes)
    (related : Images image terms bytes) : bytes.length = terms.length := by
  induction terms generalizing bytes with
  | nil => cases bytes <;> simp_all [Images]
  | cons term terms ih =>
      cases bytes with
      | nil => contradiction
      | cons b bs => simpa using congrArg Nat.succ (ih bs related.2)

theorem encodable_images (image : C → Except ε Bytes) (terms : List C)
    (encodable : ∀ term ∈ terms, ∃ b, image term = .ok b) : ∃ bytes, Images image terms bytes := by
  induction terms with
  | nil => exact ⟨[],True.intro⟩
  | cons term terms ih =>
      obtain ⟨b,head⟩ := encodable term (by simp)
      obtain ⟨rest,tail⟩ := ih (by intro t member; exact encodable t (by simp [member]))
      exact ⟨b::rest,head,tail⟩
end Lakeport.Web.Session2
