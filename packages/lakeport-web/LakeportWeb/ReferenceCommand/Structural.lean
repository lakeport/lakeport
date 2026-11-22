import LakeportHost.Protocol
import LakeportWeb.Wire.Epochs
import LakeportDataCodec.Payload
namespace Lakeport.Web.Reference.Structural
open Lakeport.Host.Protocol Lakeport.Signals Lakeport.DataCodec
/- Independent structural field domain. These fields carry no live envelope authority. -/
/-- Original arbitrary command mapper value domain, retained independently of
    the retired schema-one production serializer. No ID-independence law. -/
inductive CommandFields where
  | fetchBase (hostCommitId index : Nat) (ticket : Wire.Request.AppTicketEpoch Nat)
      (request : Nat) (query : String)
  | fetchRow (hostCommitId index : Nat) (ticket : Wire.Request.AppTicketEpoch Nat)
      (key serial : Nat) (query : String)
  deriving Repr, DecidableEq

namespace CommandFields

def canonicalDataCode : DataCode :=
  .sum (.prod .nat (.prod .nat (.prod .nat (.prod .nat (.prod .nat (.prod .nat .string))))))
    (.prod .nat (.prod .nat (.prod .nat (.prod .nat (.prod .nat (.prod .nat (.prod .nat .string)))))))

def toTerm : CommandFields → Term
  | .fetchBase commit index epoch request query =>
      .left (.pair (.nat commit) (.pair (.nat index) (.pair (.nat epoch.owner)
        (.pair (.nat epoch.lifetime) (.pair (.nat epoch.reload) (.pair (.nat request) (.string query)))))))
  | .fetchRow commit index epoch key serial query =>
      .right (.pair (.nat commit) (.pair (.nat index) (.pair (.nat epoch.owner)
        (.pair (.nat epoch.lifetime) (.pair (.nat epoch.reload) (.pair (.nat key) (.pair (.nat serial) (.string query))))))))

def payload (value : CommandFields) : DataCodec.Payload := ⟨0,canonicalDataCode,toTerm value⟩
inductive EncodeError where
  | outOfRange | codec (error : DataCodec.Error)
  deriving Repr, DecidableEq

def numbers : CommandFields → List Nat
  | .fetchBase commit index epoch request _ =>
      [commit,index,epoch.owner,epoch.lifetime,epoch.reload,request]
  | .fetchRow commit index epoch key serial _ =>
      [commit,index,epoch.owner,epoch.lifetime,epoch.reload,key,serial]
def bounded (value : CommandFields) : Bool :=
  (numbers value).all fun number => decide (number < 2^32)

/-- The actual encoder earns the complete original DTO field range. -/
structure Checked where
  value : CommandFields
  bounded : value.bounded = true

def check (value : CommandFields) : Except EncodeError Checked :=
  if h : value.bounded = true then .ok ⟨value,h⟩ else .error .outOfRange

def encode (limits : Limits) (value : CommandFields) : Except EncodeError Bytes := do
  let checked ← check value
  (encodePayload limits (payload checked.value)).mapError EncodeError.codec

@[simp] theorem check_checked (command : Checked) : check command.value = .ok command := by
  cases command with
  | mk value bound => simp only [check,bound,dite_true]

def checkCommands (commands : List CommandFields) := commands.mapM check
@[simp] theorem checkCommands_checked (commands : List Checked) :
    checkCommands (commands.map Checked.value) = .ok commands := by
  induction commands with
  | nil => rfl
  | cons command commands ih =>
      simp only [checkCommands,List.map_cons,List.mapM_cons,check_checked,bind,Except.bind]
      simp only [checkCommands] at ih
      rw [ih]
      rfl

def fromTerm : Term → Option CommandFields
  | .left (.pair (.nat commit) (.pair (.nat index) (.pair (.nat owner)
      (.pair (.nat lifetime) (.pair (.nat reload) (.pair (.nat request) (.string query))))))) =>
      some (.fetchBase commit index ⟨owner,lifetime,reload⟩ request query)
  | .right (.pair (.nat commit) (.pair (.nat index) (.pair (.nat owner)
      (.pair (.nat lifetime) (.pair (.nat reload) (.pair (.nat key) (.pair (.nat serial) (.string query)))))))) =>
      some (.fetchRow commit index ⟨owner,lifetime,reload⟩ key serial query)
  | _ => none

@[simp] theorem from_toTerm (value : CommandFields) : fromTerm (toTerm value) = some value := by
  cases value <;> rfl

/-- Actual encoding retains every mapper-supplied field and its u32 admission. -/
theorem encoded_exact (limits : Limits) (value : CommandFields) (bytes : Bytes)
    (encoded : encode limits value = .ok bytes) :
    bounded value = true ∧ decodePayload limits bytes = .ok (payload value) := by
  unfold encode check at encoded
  split at encoded
  · rename_i bound
    simp only [bind,Except.bind] at encoded
    have actual : encodePayload limits (payload value) = .ok bytes := by
      cases h : encodePayload limits (payload value) <;> simp_all [Except.mapError]
    exact ⟨bound,encoded_payload_roundtrip limits (payload value) bytes actual⟩
  · contradiction

theorem rejected_overflow (limits : Limits) (value : CommandFields)
    (overflow : bounded value = false) : encode limits value = .error .outOfRange := by
  simp [encode,check,overflow,bind,Except.bind]

/-- Successful canonical decoding recovers the complete original DTO value. -/
theorem encoded_fields (limits : Limits) (value : CommandFields) (bytes : Bytes)
    (encoded : encode limits value = .ok bytes) :
    (decodePayload limits bytes).toOption.bind (fun payload => fromTerm payload.term) = some value := by
  rw [(encoded_exact limits value bytes encoded).2]
  exact from_toTerm value

/-- The mapper receives the actual assigned ID; every DTO field may depend on it. -/
def image (limits : Limits) (mapper : CommandId → C → CommandFields)
    (id : CommandId) (command : C) : Except EncodeError Bytes := encode limits (mapper id command)
end CommandFields
end Lakeport.Web.Reference.Structural
