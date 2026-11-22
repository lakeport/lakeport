import App
open AppSlice ViewApi
namespace Independent
-- Expectations are fixed from the requested behavior, not computed by prepare/send.
def wire (s : State) (tag : String) (args : List String := []) : Wire := ⟨s.epoch, tag, args⟩
def require (ok : Bool) (label : String) : IO Unit :=
  unless ok do throw (IO.userError label)
def accepted (b : Boundary) (label : String) : IO State := do
  require (b.error == none) (label ++ ": rejected")
  require ((view b.state).valid) (label ++ ": invalid view")
  require (checkedView b.state).isSome (label ++ ": no checked view")
  return b.state
def denied (s : State) (b : Boundary) (err : ReceiveError) (label : String) : IO State := do
  require (b.error == some err) (label ++ ": wrong error")
  require (reprStr b.state == reprStr s) (label ++ ": whole state changed")
  require b.commands.isEmpty (label ++ ": commands leaked")
  return b.state
def replyArgs (t : Ticket) : List String :=
  [toString t.epoch.owner, toString t.epoch.lifetime, toString t.epoch.reload, toString t.request, "42"]
#eval do
  let mut s := initial
  s ← denied s (receive s (wire s "form.submit")) (.transition (.form .required)) "empty"
  s ← accepted (receive s (wire s "form.edit" ["Ada"])) "edit"
  s ← accepted (receive s (wire s "form.submit")) "submit"
  require (s.form.draft == "Ada" && s.form.submitted.map Form.Name.value == some "Ada") "submitted value"
  for _ in List.range 10 do
    s ← accepted (receive s (wire s "counter.increment")) "increment"
  require (s.counter.count == 10) "count ten"
  s ← denied s (receive s (wire s "counter.increment")) (.transition (.counter .cap)) "cap"
  s ← accepted (receive s (wire s "rows.reverse")) "reverse"
  require (s.rows.map KeyedList.Row.key == [2,1]) "reverse order"
  s ← accepted (receive s (wire s "rows.remove" ["1"])) "delete"
  require (s.rows.map KeyedList.Row.key == [2] && s.nextKey == 3) "delete frontier"
  s ← denied s (receive s (wire s "rows.append" ["1", "reused"])) (.transition .keyReuse) "reuse"
  s ← accepted (receive s (wire s "rows.append" ["3", "fresh"])) "append"
  require (s.rows.map KeyedList.Row.key == [2,3] && s.nextKey == 4) "fresh frontier"
  let request := receive s (wire s "resource.request")
  s ← accepted request "request"
  let old := current s
  require (request.commands == [Command.fetch ⟨⟨7,0,0⟩,1⟩ "Ada"]) "request ticket"
  -- Row removal leaves the app-owned pending request alive.
  s ← accepted (receive s (wire s "rows.remove" ["3"])) "pending row deletion"
  require (s.pending && current s == old) "resource became row-owned"
  let oldField : Field := ⟨s.epoch, .name⟩
  s ← accepted (receive s (wire s "lifecycle.reload" ["1"])) "reload"
  require (s.epoch == (⟨7,0,1⟩ : Epoch) && !s.pending) "reload epoch"
  s ← denied s (receive s (wire s "resource.reply" (replyArgs old))) (.transition .staleReply) "old reply"
  s ← denied s (receive s ⟨old.epoch,"counter.increment",[]⟩) (.transition .staleEpoch) "old event"
  let routed := route oldField "stale"
  s ← denied s (receive s ⟨routed.epoch,"form.edit",["stale"]⟩) (.transition .staleEpoch) "old field"
  let request2 := receive s (wire s "resource.request")
  s ← accepted request2 "new request"
  require (request2.commands == [Command.fetch ⟨⟨7,0,1⟩,2⟩ "Ada"]) "new ticket"
  s ← accepted (receive s (wire s "resource.reply" (replyArgs (current s)))) "current reply"
  require (s.answer == some 42 && !s.pending) "answer"
  s ← denied s (receive s (wire s "rows.remove" ["oops"])) (.decode .natural) "malformed natural"
  s ← denied s (receive s (wire s "form.submit" ["extra"])) (.decode .tagOrArity) "arity"
  s ← denied s (receive s (wire s "unknown")) (.decode .tagOrArity) "tag"
  IO.println "PASS coherent Wire/decode/hostStep/view trace; 10 increments; 9 atomic denials; app-owned resource"
end Independent
