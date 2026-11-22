import LakeportWeb.Session2.FirstLaws
import LakeportWeb.Session2.Simulation
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals DataCodec

/-- Encoding receives exactly the machine's assigned IDs, in command order. -/
theorem assigned_ids (commit : CommitId) (commands : List C) :
    (assignedTerms commit commands).map Prod.fst =
      (Machine.stamp commit commands).map (·.id) := by
  simp [assignedTerms,Machine.stamp,List.map_map,Function.comp_def]

/-- The actual batch encoder checks every actual assigned ID and opaque value. -/
theorem batch_assigned (spec : Spec D Msg Meta Ref CE IE E F C)
    (kind : CallClass) (commit : CommitId) (commands : List C) (bytes : List Bytes)
    (encoded : spec.batch kind commit commands = .ok bytes) :
    Images spec.assignedImage (assignedTerms commit commands) bytes :=
  batch_images spec.assignedImage (spec.profile.bounds kind) _ _ encoded

/-- Held acknowledgments encode using the held commit, with the same assigned
    IDs as the machine's release envelope; no admission bound is reapplied. -/
theorem held_images_assigned (spec : Spec D Msg Meta Ref CE IE E F C)
    (held : Held C) (bytes : List Bytes)
    (encoded : commonImages spec.assignedImage (assignedTerms held.commitId held.commands) = .ok bytes) :
    Images spec.assignedImage (assignedTerms held.commitId held.commands) bytes :=
  commonImages_sound _ _ _ encoded
/-- The actual ACK producer releases exactly the IDs used while encoding, in
    the same order as the held typed commands and the machine envelope. -/
theorem ack_assigned_ids (spec : Spec D Msg Meta Ref CE IE E F C)
    (old : Ready spec) (held : Held C) (commit : held.commitId = old.machine.commitId)
    (seq : Nat) :
    AllPrepared (fun candidate => candidate.presented.map (·.id) =
      (assignedTerms held.commitId held.commands).map Prod.fst)
      (prepareHeldAck spec old held commit seq) := by
  unfold prepareHeldAck
  split
  · trivial
  · rename_i bytes encoded
    change (stampedImages held.commitId bytes).map (·.id) = _
    rw [assigned_ids]
    apply stamped_ids
    simpa using images_count spec.assignedImage (assignedTerms held.commitId held.commands) bytes
      (commonImages_sound _ _ _ encoded)

theorem items_command_failure (image : C → Except ε Bytes) (cap start used : Nat)
    (terms : List C) (index : Nat) (error : ε)
    (failed : encodeItems image cap start used terms = .error (.command index error)) :
    start ≤ index ∧ ∃ term, terms[index-start]? = some term ∧ image term = .error error := by
  induction terms generalizing start used with
  | nil => contradiction
  | cons term terms ih =>
      cases encoded : image term with
      | error reason =>
          simp only [encodeItems,encoded,Except.mapError,bind,Except.bind] at failed
          cases failed
          exact ⟨Nat.le_refl _,term,by simp,encoded⟩
      | ok bytes =>
          simp only [encodeItems,encoded,Except.mapError,bind,Except.bind] at failed
          split at failed
          · simp at failed
          · cases tail : encodeItems image cap (start+1) (used+bytes.length) terms with
            | ok rest => simp [tail,bind,Except.bind] at failed
            | error reason =>
                simp only [tail,bind,Except.bind] at failed
                cases failed
                obtain ⟨bound,next,found,invalid⟩ := ih (start+1) (used+bytes.length) tail
                refine ⟨by omega,next,?_,invalid⟩
                have offset : index-start = (index-(start+1))+1 := by omega
                simpa [offset] using found

/-- A reported command error names the very ID supplied to that encoder,
    including repeated typed values. No position can be silently reassigned. -/
theorem batch_command_failure (spec : Spec D Msg Meta Ref CE IE E F C)
    (kind : CallClass) (commit : CommitId) (commands : List C) (index : Nat) (error : CE)
    (failed : spec.batch kind commit commands = .error (.command index error)) :
    ∃ command, commands[index]? = some command ∧
      spec.commandImage ⟨commit,index⟩ command = .error error := by
  unfold Spec.batch encodeBatch at failed
  split at failed
  · simp at failed
  · obtain ⟨_,pair,found,invalid⟩ := items_command_failure spec.assignedImage _ 0 0 _ index error failed
    simp only [Nat.sub_zero,assignedTerms,List.getElem?_map,List.getElem?_zipIdx,Nat.zero_add] at found
    cases source : commands[index]? with
    | none => simp [source] at found
    | some command =>
        simp only [source,Option.map_some,Option.some.injEq] at found
        subst pair
        exact ⟨command,rfl,invalid⟩

end Lakeport.Web.Session2
