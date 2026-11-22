import Lakeport.Producer.CommandBytes.Mount
namespace Lakeport.Producer.CommandBytes
open App Signals DataCodec
variable {s : Schema}
inductive EncodeError where
  | notCommand | codec (error : DataCodec.Error)
  deriving Repr, DecidableEq
inductive DecodeError where
  | codec (error : DataCodec.Error) | wrongEpoch | wrongCode | notCommand
  deriving Repr, DecidableEq

def commandPayload (s : Schema) (term : Term) : Payload := ⟨s.moduleEpoch.value,s.commandCode,term⟩
def encodeCommand (mounted : Mounted s) (term : Term) : Except EncodeError Bytes :=
  match checkCommand s s.commandCode term with
  | none => .error .notCommand
  | some _ => (encodePayload mounted.limits (commandPayload s term)).mapError EncodeError.codec

/-- Typed command is transient. Only its accompanying Term/bytes may cross a retention seam. -/
def checkPayload (s : Schema) (p : Payload) : Except DecodeError (Term × s.Command) :=
  if p.moduleEpoch ≠ s.moduleEpoch.value then .error .wrongEpoch
  else if p.code ≠ s.commandCode then .error .wrongCode
  else match checkCommand s s.commandCode p.term with
    | none => .error .notCommand
    | some command => .ok (p.term,command)

def decodeCommand (mounted : Mounted s) (bytes : Bytes) : Except DecodeError (Term × s.Command) := do
  let p ← (decodePayload mounted.limits bytes).mapError DecodeError.codec
  checkPayload s p

@[simp] theorem map_error_success (x : Except ε α) (f : ε → ε') (value : α) :
    x.mapError f = .ok value ↔ x = .ok value := by cases x <;> simp [Except.mapError]

theorem encode_image (mounted : Mounted s) (term : Term) (bytes : Bytes) :
    encodeCommand mounted term = .ok bytes ↔
      ∃ command, checkCommand s s.commandCode term = some command ∧
        encodePayload mounted.limits (commandPayload s term) = .ok bytes := by
  unfold encodeCommand
  cases checked : checkCommand s s.commandCode term with
  | none => simp [checked]
  | some command => simp [checked,map_error_success]

theorem command_sound (mounted : Mounted s) (term : Term) (bytes : Bytes)
    (done : encodeCommand mounted term = .ok bytes) :
    schemaValid s.declarations = true ∧ refsKnown s.declarations s.commandCode = true ∧
    (∃ command, s.commandRepr.toTerm command = term ∧ WT s.declarations s.commandCode term) ∧
      Fits mounted.limits (commandPayload s term) ∧ bytes = payloadBytes (commandPayload s term) := by
  obtain ⟨command,checked,encoded⟩ := (encode_image mounted term bytes).mp done
  have typed := Producer.command_sound s s.commandCode term command checked
  have image := (encode_payload_image mounted.limits (commandPayload s term) bytes).mp encoded
  exact ⟨s.registry.schema,mounted.known,⟨command,typed.2.1,typed.2.2⟩,image⟩

theorem command_cap (mounted : Mounted s) (term : Term) (bytes : Bytes)
    (done : encodeCommand mounted term = .ok bytes) : bytes.length ≤ mounted.limits.maxBytes := by
  obtain ⟨_,_,encoded⟩ := (encode_image mounted term bytes).mp done
  exact encode_payload_cap mounted.limits (commandPayload s term) bytes encoded

theorem typed_encode (mounted : Mounted s) (command : s.Command) :
    encodeCommand mounted (s.commandRepr.toTerm command) =
      (encodePayload mounted.limits (commandPayload s (s.commandRepr.toTerm command))).mapError EncodeError.codec := by
  simp [encodeCommand,Producer.command_roundtrip]

theorem typed_not_command_impossible (mounted : Mounted s) (command : s.Command) :
    encodeCommand mounted (s.commandRepr.toTerm command) ≠ .error .notCommand := by
  rw [typed_encode]
  cases encoded : encodePayload mounted.limits (commandPayload s (s.commandRepr.toTerm command)) <;> simp [Except.mapError]

theorem check_payload_success (p : Payload) (term : Term) (command : s.Command) :
    checkPayload s p = .ok (term,command) ↔
      p.moduleEpoch = s.moduleEpoch.value ∧ p.code = s.commandCode ∧ p.term = term ∧
      checkCommand s s.commandCode term = some command := by
  constructor
  · intro done
    unfold checkPayload at done
    split at done
    · contradiction
    · rename_i epoch
      split at done
      · contradiction
      · rename_i code
        split at done
        · contradiction
        · rename_i value checked
          have pair := Except.ok.inj done
          have termEq := congrArg Prod.fst pair
          have commandEq := congrArg Prod.snd pair
          change p.term = term at termEq
          change value = command at commandEq
          refine ⟨Classical.byContradiction epoch,Classical.byContradiction code,termEq,?_⟩
          rw [termEq,commandEq] at checked
          exact checked
  · rintro ⟨epoch,code,termEq,checked⟩
    simp [checkPayload,epoch,code,termEq,checked]

theorem decode_image (mounted : Mounted s) (bytes : Bytes) (term : Term) (command : s.Command) :
    decodeCommand mounted bytes = .ok (term,command) ↔
      ∃ p, decodePayload mounted.limits bytes = .ok p ∧ p.moduleEpoch = s.moduleEpoch.value ∧
        p.code = s.commandCode ∧ p.term = term ∧ checkCommand s s.commandCode term = some command := by
  constructor
  · intro done
    unfold decodeCommand at done
    obtain ⟨p,parsed,next⟩ := (except_bind_ok _ _ _).mp done
    have grammar := (map_error_success _ _ _).mp parsed
    exact ⟨p,grammar,(check_payload_success p term command).mp next⟩
  · rintro ⟨p,parsed,next⟩
    unfold decodeCommand
    exact (except_bind_ok _ _ _).mpr ⟨p,(map_error_success _ _ _).mpr parsed,(check_payload_success p term command).mpr next⟩

theorem encode_decode (mounted : Mounted s) (term : Term) (bytes : Bytes) (command : s.Command)
    (checked : checkCommand s s.commandCode term = some command)
    (encoded : encodeCommand mounted term = .ok bytes) :
    decodeCommand mounted bytes = .ok (term,command) := by
  obtain ⟨_,_,image⟩ := (encode_image mounted term bytes).mp encoded
  exact (decode_image mounted bytes term command).mpr
    ⟨commandPayload s term,encoded_payload_roundtrip mounted.limits _ _ image,rfl,rfl,rfl,checked⟩

theorem decode_encode (mounted : Mounted s) (bytes : Bytes) (term : Term) (command : s.Command)
    (decoded : decodeCommand mounted bytes = .ok (term,command)) : encodeCommand mounted term = .ok bytes := by
  obtain ⟨p,parsed,epoch,code,termEq,checked⟩ := (decode_image mounted bytes term command).mp decoded
  have image := (payload_converse mounted.limits bytes p parsed).2.2
  have payloadEq : p = commandPayload s term := by cases p; simp_all [commandPayload]
  exact (encode_image mounted term bytes).mpr ⟨command,checked,payloadEq ▸ image⟩
theorem check_payload_epoch (p : Payload) :
    checkPayload s p = .error .wrongEpoch ↔ p.moduleEpoch ≠ s.moduleEpoch.value := by
  by_cases epoch : p.moduleEpoch = s.moduleEpoch.value <;>
    by_cases code : p.code = s.commandCode <;>
    cases checked : checkCommand s s.commandCode p.term <;>
    simp [checkPayload,epoch,code,checked]
theorem check_payload_code (p : Payload) :
    checkPayload s p = .error .wrongCode ↔ p.moduleEpoch = s.moduleEpoch.value ∧ p.code ≠ s.commandCode := by
  by_cases epoch : p.moduleEpoch = s.moduleEpoch.value <;>
    by_cases code : p.code = s.commandCode <;>
    cases checked : checkCommand s s.commandCode p.term <;>
    simp [checkPayload,epoch,code,checked]
theorem check_payload_not_command (p : Payload) :
    checkPayload s p = .error .notCommand ↔ p.moduleEpoch = s.moduleEpoch.value ∧ p.code = s.commandCode ∧ checkCommand s s.commandCode p.term = none := by
  by_cases epoch : p.moduleEpoch = s.moduleEpoch.value <;>
    by_cases code : p.code = s.commandCode <;>
    cases checked : checkCommand s s.commandCode p.term <;>
    simp [checkPayload,epoch,code,checked]
theorem check_payload_codec (p : Payload) (e : DataCodec.Error) :
    checkPayload s p ≠ .error (.codec e) := by
  by_cases epoch : p.moduleEpoch = s.moduleEpoch.value <;>
    by_cases code : p.code = s.commandCode <;>
    cases checked : checkCommand s s.commandCode p.term <;>
    simp [checkPayload,epoch,code,checked]

theorem decode_codec (mounted : Mounted s) (bytes : Bytes) (error : DataCodec.Error) :
    decodeCommand mounted bytes = .error (.codec error) ↔ decodePayload mounted.limits bytes = .error error := by
  cases parsed : decodePayload mounted.limits bytes with
  | error e => simp [decodeCommand,parsed,Except.mapError]
  | ok p => simp [decodeCommand,parsed,Except.mapError,check_payload_codec]
theorem decode_epoch (mounted : Mounted s) (bytes : Bytes) :
    decodeCommand mounted bytes = .error .wrongEpoch ↔
      ∃ p, decodePayload mounted.limits bytes = .ok p ∧ p.moduleEpoch ≠ s.moduleEpoch.value := by
  cases parsed : decodePayload mounted.limits bytes with
  | error e => simp [decodeCommand,parsed,Except.mapError]
  | ok p => simp [decodeCommand,parsed,Except.mapError,check_payload_epoch]
theorem decode_code (mounted : Mounted s) (bytes : Bytes) :
    decodeCommand mounted bytes = .error .wrongCode ↔
      ∃ p, decodePayload mounted.limits bytes = .ok p ∧ p.moduleEpoch = s.moduleEpoch.value ∧ p.code ≠ s.commandCode := by
  cases parsed : decodePayload mounted.limits bytes with
  | error e => simp [decodeCommand,parsed,Except.mapError]
  | ok p => simp [decodeCommand,parsed,Except.mapError,check_payload_code]
theorem decode_not_command (mounted : Mounted s) (bytes : Bytes) :
    decodeCommand mounted bytes = .error .notCommand ↔
      ∃ p, decodePayload mounted.limits bytes = .ok p ∧ p.moduleEpoch = s.moduleEpoch.value ∧ p.code = s.commandCode ∧ checkCommand s s.commandCode p.term = none := by
  cases parsed : decodePayload mounted.limits bytes with
  | error e => simp [decodeCommand,parsed,Except.mapError]
  | ok p => simp [decodeCommand,parsed,Except.mapError,check_payload_not_command]
end Lakeport.Producer.CommandBytes
