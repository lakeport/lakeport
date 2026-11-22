import LakeportWeb.Wire2.ReplySemanticDecode
namespace SemanticReplyWitnesses
open Lakeport Lakeport.Web Lakeport.Web.Wire2
open Reply2.Structural

def header : Header := ⟨.presented, ⟨7,11,13⟩, 2, 19, 23, .idle, 19, none, none, false, .acceptExternal⟩
def presented : Message := ⟨header, [], [⟨19,0,[]⟩,⟨19,1,[]⟩], none, none⟩
def initial : Message := ⟨{ header with outcome := .committed, phase := .awaitAck, releasedThrough := 0, held := some ⟨19,0⟩ }, [], [], none, some ⟨.publicOnly,[]⟩⟩
-- Every malformed specimen must serialize structurally and be refused by BOTH
-- check and the actual public decoder. No fallback or unchecked public Message.
def refused (raw : Message) : Bool :=
  (match Reply2.check raw with | .error .invalidHeader => true | _ => false) &&
  (match Reply2.Structural.encode raw with
   | .ok bytes => match Reply2.decode bytes with | .error .invalidHeader => true | _ => false
   | .error _ => false)
def admitted (raw : Message) : Bool :=
  match Reply2.check raw with
  | .error _ => false
  | .ok checked => checked.fields == raw &&
    match Reply2.encode checked with
    | .error _ => false
    | .ok bytes => match Reply2.decode bytes with
      | .ok decoded => decoded.fields == raw
      | .error _ => false

def cases : List (String × Bool) := [
  ("semantic-presented", admitted presented),
  ("semantic-initial", admitted initial),
  ("invalid-phase", refused { presented with header := { header with phase := .awaitAck } }),
  ("invalid-held-phase", refused { presented with header := { header with held := some ⟨19,1⟩ } }),
  ("invalid-held-commit", refused { initial with header := { initial.header with held := some ⟨18,1⟩ } }),
  ("invalid-held-release", refused { initial with header := { initial.header with releasedThrough := 19, held := some ⟨19,1⟩ } }),
  ("invalid-release-watermark", refused { presented with header := { header with releasedThrough := 20 } }),
  ("invalid-commandID", refused { presented with presented := [⟨18,0,[]⟩] }),
  ("invalid-command-index", refused { presented with presented := [⟨19,1,[]⟩] }),
  ("invalid-duplicate-index", refused { presented with presented := [⟨19,0,[]⟩,⟨19,0,[]⟩] }),
  ("invalid-unreleased-command", refused { presented with header := { header with releasedThrough := 18 } }),
  ("invalid-initialAppInfo", refused { presented with appInfo := some ⟨.publicOnly,[]⟩ }),
  ("invalid-corrective-held", refused { initial with header := { initial.header with outcome := .noCommit .denied, held := some ⟨19,1⟩ }, ops := [.createText 1 "corrective"] }),
  ("invalid-committed-commands", refused { initial with presented := [⟨19,0,[]⟩] }),
  ("invalid-undispatched", refused { presented with header := { header with undispatched := some ⟨19,1⟩ } })]
#eval do
  for (name, passed) in cases do
    IO.println s!"{name} {passed}"
    unless passed do throw (IO.userError s!"{name} failed")
#print axioms Reply2.check_sound
#print axioms Reply2.decode_sound
#print axioms Reply2.encode_valid
#print axioms Reply2.decode_encode
#print axioms Reply2.encode_decode
#print axioms Reply2.Structural.encode_productive
end SemanticReplyWitnesses
