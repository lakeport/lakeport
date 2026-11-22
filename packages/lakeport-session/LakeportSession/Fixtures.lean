import LakeportSession.Broker
namespace LakeportSession.Fixtures
def id : OriginId := ⟨⟨1⟩,⟨2⟩,⟨3⟩,0⟩
def otherRoute : OriginId := {id with route := ⟨99⟩}
def p : Payload := ⟨⟨#[1]⟩,⟨#[2,3]⟩⟩
def q : Payload := ⟨⟨#[1]⟩,⟨#[4]⟩⟩
def empty : Broker := init ⟨20,50,100⟩
def held : Broker := (enroll empty id p).state
def ready : Broker := (releaseRecorded held id).state
def sent : Broker := (commitBegin ready id).state
def uncertain : Broker := (markUnknown sent id).state
def done : Broker := (complete uncertain id q).state
def delivered : Broker := (deliveredAppCommit done id ⟨77⟩).state
/-- Frozen independent expected observations; no implementation-derived oracle. -/
def cases : List (String × Bool) := [
  ("initial-empty", decide (lookup empty id = none)),
  ("productive-enroll", decide (lookup held id = some p) && !eligible held id),
  ("productive-release-peek", decide (peek ready id = some p)),
  ("productive-go", decide ((commitBegin ready id).go = some ⟨id⟩)),
  ("productive-complete-deliver", decide (completionFor delivered id = some q) &&
    decide (delivered.deliveries = [⟨id,⟨77⟩⟩])),
  ("full-origin", decide (lookup held otherRoute = none)),
  ("go-once", decide ((commitBegin sent id).go = none)),
  ("withdraw-after-go", decide ((withdraw sent id).state = sent) &&
    decide ((withdraw sent id).error = some .wrongPhase)),
  ("immutable-duplicate", decide ((enroll held id q).state = held) &&
    decide ((enroll held id q).error = some .conflict)),
  ("idempotent-enroll", decide ((enroll held id p).state = held)),
  ("reject-exact-old", decide ((commitBegin held id).state = held)),
  ("reenroll-no-resurrection", decide ((commitBegin (enroll sent id p).state id).go = none)),
  ("unknown-no-resend", !eligible uncertain id && decide ((commitBegin uncertain id).go = none)),
  ("known-completion-no-new-unknown", decide ((markUnknown done id).state = done)),
  ("completion-idempotent", decide ((complete done id q).state = done)),
  ("completion-conflict", decide ((complete done id p).state = done) &&
    decide ((complete done id p).error = some .conflict)),
  ("record-budget-failure-still-no-resend", let full := {sent with budget := ⟨20,0,100⟩};
    decide ((markUnknown full id).state = full) && decide ((commitBegin full id).go = none)),
  ("payload-budget-old", let small := init ⟨20,50,0⟩;
    decide ((enroll small id p).state = small) &&
    decide ((enroll small id p).error = some .resourceLimit)),
  ("entry-budget-old", let small := init ⟨0,50,100⟩;
    decide ((enroll small id p).state = small)),
  ("withdrawn-never-go", let w := (withdraw ready id).state;
    decide ((commitBegin (enroll w id p).state id).go = none)),
  ("word-exhaustion", decide (incrementWord 8 255 = none))]
end LakeportSession.Fixtures

def main : IO Unit := do
  for (name, passed) in LakeportSession.Fixtures.cases do
    IO.println s!"{if passed then "PASS" else "FAIL"} {name}"
