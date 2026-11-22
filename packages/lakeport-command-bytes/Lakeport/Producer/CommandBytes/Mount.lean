import Lakeport.Producer
import LakeportDataCodec.Payload
namespace Lakeport.Producer.CommandBytes
open App Signals DataCodec

structure Configuration where
  moduleEpoch : Nat
  declarations : DataDecls
  commandCode : DataCode
  limits : Limits

def configurationOf (s : Schema) (limits : Limits) : Configuration :=
  ⟨s.moduleEpoch.value,s.declarations,s.commandCode,limits⟩
def minimal (c : Configuration) : Payload := ⟨c.moduleEpoch,c.commandCode,.unit⟩

def idsUnique (ds : DataDecls) : Bool := decide (ds.map DataDecl.id).Nodup
def fieldsKnown (ds : DataDecls) : Bool :=
  ds.all (fun d => d.constructors.all (fun fields => fields.all (refsKnown ds)))

inductive MountError where
  | unknownCommandReference
  | envelope (error : DataCodec.Error)
  deriving Repr, DecidableEq
inductive ConfigurationError where
  | nonuniqueDeclarations | unknownFieldReference | unknownCommandReference
  | envelope (error : DataCodec.Error)
  deriving Repr, DecidableEq

def checkConfiguration (c : Configuration) : Except ConfigurationError Unit :=
  if idsUnique c.declarations = true then
    if fieldsKnown c.declarations = true then
      if refsKnown c.declarations c.commandCode = true then
        match encodePayload c.limits (minimal c) with
        | .error e => .error (.envelope e)
        | .ok _ => .ok ()
      else .error .unknownCommandReference
    else .error .unknownFieldReference
  else .error .nonuniqueDeclarations

/-- Proofs are earned by actual mount; no command inhabitance or universal fit is asserted. -/
structure Mounted (s : Schema) where
  limits : Limits
  known : refsKnown s.declarations s.commandCode = true
  minimalFits : Fits limits (minimal (configurationOf s limits))

def mount (s : Schema) (limits : Limits) : Except MountError (Mounted s) :=
  if known : refsKnown s.declarations s.commandCode = true then
    match encoded : encodePayload limits (minimal (configurationOf s limits)) with
    | .error error => .error (.envelope error)
    | .ok bytes => .ok ⟨limits,known,((encode_payload_image _ _ _).mp encoded).1⟩
  else .error .unknownCommandReference

def liftMountError : MountError → ConfigurationError
  | .unknownCommandReference => .unknownCommandReference
  | .envelope error => .envelope error

theorem schema_checks (ds : DataDecls) : schemaValid ds = true ↔ idsUnique ds = true ∧ fieldsKnown ds = true := by
  simp [schemaValid,idsUnique,fieldsKnown]

theorem typed_schema_checks (s : Schema) : idsUnique s.declarations = true ∧ fieldsKnown s.declarations = true :=
  (schema_checks s.declarations).mp s.registry.schema

theorem mount_sound (s : Schema) (limits : Limits) (mounted : Mounted s)
    (done : mount s limits = .ok mounted) :
    mounted.limits = limits ∧ schemaValid s.declarations = true ∧
      refsKnown s.declarations s.commandCode = true ∧ Fits limits (minimal (configurationOf s limits)) := by
  have learnedKnown := mounted.known
  have learnedFits := mounted.minimalFits
  unfold mount at done
  split at done
  · split at done
    · contradiction
    · cases done
      exact ⟨rfl,s.registry.schema,learnedKnown,learnedFits⟩
  · contradiction

theorem typed_configuration_formula (s : Schema) (limits : Limits) :
    checkConfiguration (configurationOf s limits) =
      if refsKnown s.declarations s.commandCode = true then
        match encodePayload limits (minimal (configurationOf s limits)) with
        | .error e => .error (.envelope e)
        | .ok _ => .ok ()
      else .error .unknownCommandReference := by
  have checks := typed_schema_checks s
  simp only [checkConfiguration,configurationOf,checks.1,checks.2,ite_true]
  rfl

theorem typed_configuration_agreement (s : Schema) (limits : Limits) :
    checkConfiguration (configurationOf s limits) =
      ((mount s limits).map (fun _ => ())).mapError liftMountError := by
  rw [typed_configuration_formula]
  cases result : mount s limits with
  | ok mounted =>
    have law := mount_sound s limits mounted result
    have encoded := (encode_payload_image limits (minimal (configurationOf s limits)) _).mpr ⟨law.2.2.2,rfl⟩
    simp only [law.2.2.1,ite_true,encoded]
    rfl
  | error error =>
    unfold mount at result
    split at result
    · rename_i known
      split at result
      · rename_i e encoded
        cases result
        simp only [known,ite_true,encoded]
        rfl
      · contradiction
    · rename_i unknown
      cases result
      simp only [unknown,ite_false]
      rfl

theorem typed_malformed_unreachable (s : Schema) (limits : Limits) :
    checkConfiguration (configurationOf s limits) ≠ .error .nonuniqueDeclarations ∧
    checkConfiguration (configurationOf s limits) ≠ .error .unknownFieldReference := by
  rw [typed_configuration_agreement]
  cases result : mount s limits with
  | ok mounted => simp [Except.map,Except.mapError]
  | error error => cases error <;> simp [Except.map,Except.mapError,liftMountError]
theorem configuration_success (c : Configuration) :
    checkConfiguration c = .ok () ↔ schemaValid c.declarations = true ∧
      refsKnown c.declarations c.commandCode = true ∧ Fits c.limits (minimal c) := by
  constructor
  · intro done
    unfold checkConfiguration at done
    split at done
    · rename_i ids
      split at done
      · rename_i fields
        split at done
        · rename_i known
          split at done
          · contradiction
          · rename_i bytes encoded
            exact ⟨(schema_checks _).mpr ⟨ids,fields⟩,known,((encode_payload_image _ _ _).mp encoded).1⟩
        · contradiction
      · contradiction
    · contradiction
  · rintro ⟨valid,known,fits⟩
    obtain ⟨ids,fields⟩ := (schema_checks _).mp valid
    have encoded := (encode_payload_image c.limits (minimal c) _).mpr ⟨fits,rfl⟩
    simp [checkConfiguration,ids,fields,known,encoded]

theorem mount_success (s : Schema) (limits : Limits) :
    (∃ mounted, mount s limits = .ok mounted) ↔ refsKnown s.declarations s.commandCode = true ∧
      Fits limits (minimal (configurationOf s limits)) := by
  constructor
  · rintro ⟨mounted,done⟩
    have law := mount_sound s limits mounted done
    exact law.2.2
  · rintro ⟨known,fits⟩
    have encoded := (encode_payload_image limits (minimal (configurationOf s limits)) _).mpr ⟨fits,rfl⟩
    unfold mount
    split
    · split
      · rename_i error failed
        have impossible := failed.symm.trans encoded
        contradiction
      · exact ⟨_,rfl⟩
    · contradiction
end Lakeport.Producer.CommandBytes
