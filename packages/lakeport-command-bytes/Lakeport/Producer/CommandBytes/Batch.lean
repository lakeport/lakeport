import Lakeport.Producer.CommandBytes.Command
namespace Lakeport.Producer.CommandBytes
open App Signals DataCodec
variable {s : Schema}
structure BatchBounds where
  maxCount : Nat
  maxTotalBytes : Nat
inductive BatchError where
  | tooMany | command (index : Nat) (error : EncodeError) | totalTooLarge
  deriving Repr, DecidableEq

def byteTotal : List Bytes → Nat
  | [] => 0 | bytes::rest => bytes.length + byteTotal rest

def images (mounted : Mounted s) : List Term → List Bytes → Prop
  | [],[] => True
  | term::terms,bytes::rest => encodeCommand mounted term = .ok bytes ∧ images mounted terms rest
  | _,_ => False

def encodeItems (mounted : Mounted s) (cap index used : Nat) : List Term → Except BatchError (List Bytes)
  | [] => .ok []
  | term::terms => do
    let bytes ← (encodeCommand mounted term).mapError (BatchError.command index)
    if used + bytes.length > cap then .error .totalTooLarge else do
      let rest ← encodeItems mounted cap (index+1) (used+bytes.length) terms
      pure (bytes::rest)

def encodeBatch (mounted : Mounted s) (bounds : BatchBounds) (terms : List Term) : Except BatchError (List Bytes) :=
  if terms.length > bounds.maxCount then .error .tooMany
  else encodeItems mounted bounds.maxTotalBytes 0 0 terms

theorem images_count (mounted : Mounted s) (terms : List Term) (bytes : List Bytes)
    (related : images mounted terms bytes) : bytes.length = terms.length := by
  induction terms generalizing bytes with
  | nil => cases bytes <;> simp_all [images]
  | cons term terms ih =>
    cases bytes with
    | nil => contradiction
    | cons b bs =>
      have tail := ih bs related.2
      simp [tail]

theorem items_sound (mounted : Mounted s) (cap : Nat) (terms : List Term) (used index : Nat) (bytes : List Bytes)
    (bounded : used ≤ cap) (done : encodeItems mounted cap index used terms = .ok bytes) :
    images mounted terms bytes ∧ used + byteTotal bytes ≤ cap := by
  induction terms generalizing used index bytes with
  | nil => cases done; exact ⟨True.intro,by simp [byteTotal]; omega⟩
  | cons term terms ih =>
    simp only [encodeItems] at done
    obtain ⟨b,encoded,more⟩ := (except_bind_ok _ _ _).mp done
    have checked := (map_error_success _ _ _).mp encoded
    split at more
    · contradiction
    · rename_i within
      obtain ⟨rest,tailDone,finished⟩ := (except_bind_ok _ _ _).mp more
      have exactBytes : b::rest = bytes := Except.ok.inj finished
      rw [← exactBytes]
      have law := ih (used+b.length) (index+1) rest (by omega) tailDone
      exact ⟨⟨checked,law.1⟩,by simp only [byteTotal]; omega⟩

theorem items_complete (mounted : Mounted s) (cap : Nat) (terms : List Term) (used index : Nat) (bytes : List Bytes)
    (related : images mounted terms bytes) (bounded : used + byteTotal bytes ≤ cap) :
    encodeItems mounted cap index used terms = .ok bytes := by
  induction terms generalizing used index bytes with
  | nil => cases bytes <;> simp_all [images,encodeItems]
  | cons term terms ih =>
    cases bytes with
    | nil => contradiction
    | cons b bs =>
      have tailBound : used+b.length+byteTotal bs ≤ cap := by simpa only [byteTotal,Nat.add_assoc] using bounded
      have rest := ih (used+b.length) (index+1) bs related.2 tailBound
      have within : ¬ used+b.length > cap := by omega
      simp [encodeItems,related.1,Except.mapError,within,rest]

theorem batch_success (mounted : Mounted s) (bounds : BatchBounds) (terms : List Term) (bytes : List Bytes) :
    encodeBatch mounted bounds terms = .ok bytes ↔
    terms.length ≤ bounds.maxCount ∧ images mounted terms bytes ∧ byteTotal bytes ≤ bounds.maxTotalBytes := by
  constructor
  · intro done
    unfold encodeBatch at done
    split at done
    · contradiction
    · rename_i count
      have law := items_sound mounted bounds.maxTotalBytes terms 0 0 bytes (by omega) done
      exact ⟨by omega,law.1,by simpa using law.2⟩
  · rintro ⟨count,related,total⟩
    have within : ¬ terms.length > bounds.maxCount := by omega
    simp only [encodeBatch,if_neg within]
    exact items_complete mounted bounds.maxTotalBytes terms 0 0 bytes related (by simpa using total)

theorem batch_count_cap (mounted : Mounted s) (bounds : BatchBounds) (terms : List Term) (bytes : List Bytes)
    (done : encodeBatch mounted bounds terms = .ok bytes) :
    bytes.length = terms.length ∧ bytes.length ≤ bounds.maxCount ∧ byteTotal bytes ≤ bounds.maxTotalBytes := by
  obtain ⟨count,related,total⟩ := (batch_success mounted bounds terms bytes).mp done
  have same := images_count mounted terms bytes related
  exact ⟨same,by omega,total⟩

theorem images_canonical (mounted : Mounted s) (terms : List Term) (bytes : List Bytes)
    (related : images mounted terms bytes) : bytes = terms.map (fun term => payloadBytes (commandPayload s term)) := by
  induction terms generalizing bytes with
  | nil => cases bytes <;> simp_all [images]
  | cons term terms ih =>
    cases bytes with
    | nil => contradiction
    | cons b bs =>
      have image := (CommandBytes.command_sound mounted term b related.1).2.2.2.2
      have rest := ih bs related.2
      simp [image,rest]

theorem batch_order (mounted : Mounted s) (bounds : BatchBounds) (terms : List Term) (bytes : List Bytes)
    (done : encodeBatch mounted bounds terms = .ok bytes) :
    bytes = terms.map (fun term => payloadBytes (commandPayload s term)) :=
  images_canonical mounted terms bytes ((batch_success mounted bounds terms bytes).mp done).2.1
end Lakeport.Producer.CommandBytes
