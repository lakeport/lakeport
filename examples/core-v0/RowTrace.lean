import Candidate
open AuthoringTrial
namespace TrialOracle
private def require (ok : Bool) (label : String) : Except String Unit :=
  if ok then .ok () else .error label
private def accepted (out : Output) (label : String) : Except String State := do
  require out.rejected.isNone (label ++ ": rejected")
  require ((AuthoringCandidate.view out.state).valid && (AuthoringCandidate.checkedView out.state).isSome) (label ++ ": view")
  return out.state
private def fire (s : State) (a : Action) : Output := AuthoringCandidate.step s ⟨s.base.epoch,a⟩
private def deny (s : State) (o : Output) (e : Error) : Except String Unit := do
  require (o.rejected == some e) "denial error"
  require o.commands.isEmpty "denial commands"
  require (reprStr s == reprStr o.state) "whole wrapper rollback"
private def keys (s : State) := s.base.rows.map ViewApi.KeyedList.Row.key

def trace : Except String Unit := do
  let s := AuthoringCandidate.initial
  require (reprStr s == reprStr (State.mk AppSlice.initial 0 [] [])) "initial"
  deny s (fire s (.base (.form .submit))) (.base (.form .required))
  let s ← accepted (fire s (.base (.form (.edit "Ada")))) "edit"
  let s ← accepted (fire s (.base (.form .submit))) "submit"
  let s ← accepted (fire s (.base (.counter .increment))) "counter"
  require (s.base.counter.count == 1 && s.base.form.submitted.map ViewApi.Form.Name.value == some "Ada") "base data"
  let s ← accepted (fire s (.add "Three")) "add"
  require (keys s == [1,2,3] && s.base.nextKey == 4) "fresh add"
  let s ← accepted (fire s (.base (.rows .reverse))) "reverse"
  require (keys s == [3,2,1]) "order"
  let o := fire s (.request 3)
  let s ← accepted o "row request"
  let t : RowTicket := ⟨⟨7,0,0⟩,3,1⟩
  require (o.commands == [.fetch t "Three"] && s.pending == [t] && s.serial == 1) "request command"
  let s ← accepted (fire s (.reply t 41)) "current reply"
  require (s.pending.isEmpty && s.answers == [(3,41)]) "answer"
  deny s (fire s (.reply t 99)) .staleReply
  let s ← accepted (fire s (.request 3)) "second request"
  let t2 : RowTicket := ⟨⟨7,0,0⟩,3,2⟩
  let s ← accepted (fire s (.base .request)) "app request"
  let appTicket := AppSlice.current s.base
  let s ← accepted (fire s (.remove 3)) "remove"
  require (keys s == [2,1] && s.base.nextKey == 4 && s.pending.isEmpty && s.answers.isEmpty && s.base.pending) "cleanup and app independence"
  deny s (fire s (.reply t2 55)) .staleReply
  deny s (fire s (.remove 3)) .missingRow
  deny s (fire s (.request 3)) .missingRow
  let s ← accepted (fire s (.add "Four")) "later add"
  require (keys s == [2,1,4] && s.base.nextKey == 5) "never reuse"
  deny s (fire s (.base (.rows (.append 3 "Reuse")))) (.base .keyReuse)
  deny s (fire s (.reply t2 55)) .staleReply
  let s ← accepted (fire s (.base (.reply appTicket 73))) "app reply survives row removal"
  require (s.base.answer == some 73) "app answer"
  let s ← accepted (fire s (.request 4)) "before reload request"
  let t3 : RowTicket := ⟨⟨7,0,0⟩,4,3⟩
  let s ← accepted (fire s (.base (.reload 1))) "reload"
  require (s.base.epoch.reload == 1 && s.pending.isEmpty && s.answers.isEmpty && s.serial == 3) "reload cleanup"
  deny s (fire s (.reply t3 9)) .staleReply
  deny s (fire s (.reply t2 9)) .staleReply
  deny s (AuthoringCandidate.step s ⟨⟨7,0,0⟩,.add "Old"⟩) (.base .staleEpoch)
  deny s (fire s (.base (.reload 2))) (.base .unsupportedSchema)
  let o := fire s (.request 4)
  let s ← accepted o "fresh epoch request"
  let t4 : RowTicket := ⟨⟨7,0,1⟩,4,4⟩
  require (o.commands == [.fetch t4 "Four"]) "fresh epoch ticket"
  let s ← accepted (fire s (.reply t4 88)) "fresh epoch reply"
  require (s.answers == [(4,88)]) "fresh answer"
  return ()
#eval match trace with
  | .ok _ => IO.println "PASS hidden authoring trace"
  | .error e => throw (IO.userError e)
end TrialOracle
