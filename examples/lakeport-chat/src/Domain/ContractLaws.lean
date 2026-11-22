import Domain.ContractClient
import Domain.CodecLaws
namespace Harbor.Contract
open LakeportEffects

theorem v1_request_roundtrip (r : V1.Request) : V1.decodeRequest (V1.encodeRequest r) = some r := by
  unfold V1.decodeRequest V1.encodeRequest
  rw [Wire.decodeFields_encodeFields _ (by cases r <;> simp [V1.Request.fields])]
  cases r <;> simp [V1.Request.fields, V1.Request.ofFields, Wire.parseBool_boolField]

theorem v1_response_roundtrip (r : V1.Response) : V1.decodeResponse (V1.encodeResponse r) = some r := by
  unfold V1.decodeResponse V1.encodeResponse
  rw [Wire.decodeFields_encodeFields _ (by cases r <;> simp [V1.Response.fields])]
  cases r <;> simp [V1.Response.fields, V1.Response.ofFields, Wire.parseBool_boolField, parseDecimalNat?_repr]

open Client
#guard parseAdvertisement capabilitiesFields == some published
#guard parseAdvertisement ["CAPS", "2", "lp1v2", ""] == none
#guard parseAdvertisement ["CAPS", "1", "lp1v3", ""] == none
#guard parseAdvertisement ["CAPS", "1", "lp1v2", "unknown"] == none
#guard parseAdvertisement ["CAPS", "1", "", ""] == none
#guard parseAdvertisement [] == none
#guard !(Gate.permitsFrame {} (Wire.encode (.send "c" "i" "" "" "u" "b")))
def baseline : Gate := { advertisement := some ⟨[.v2], []⟩ }
#guard baseline.permitsFrame (Wire.encode (.send "c" "i" "" "" "u" "b"))
#guard !(baseline.permitsFrame (Wire.encode (.send "c" "i" "thread" "" "u" "b")))
#guard !(baseline.permitsFrame (Wire.encode (.postNew "p" "c" "i" "t" [] "u" "b")))
#guard !(baseline.permitsFrame (Wire.encode (.threadNew "t" "c" "m" "title" "u")))
#guard !(baseline.permitsFrame (Wire.encode (.toggleReact "c" "m" "emoji" "u")))
#guard !(baseline.permitsFrame (Wire.encode (.togglePin "c" "m" "u")))
#guard !(baseline.permitsFrame (Wire.encode (.toggleSolved "c" "t" "u")))
#guard !(baseline.permitsFrame (Wire.encode (.typing "c" "u" "name" true)))
#guard !(baseline.permitsFrame (Wire.encode .pong))
#guard !(Gate.permits {} (.httpPost 1 "/api/lp1" (Wire.encode .ping)))
#guard !(Gate.permits {} (.wsSend 1 1 (Wire.encode .ping)))
#guard !(Gate.permits {} (.wsConnect 1 "ws://example" ""))
def pending : Gate := { pending := some 5, deferred := [.httpGet 5 "/api/bootstrap", .wsConnect 3 "/ws" ""] }
#guard (pending.complete 5 200 "malformed" 6).2.isEmpty
#guard (pending.complete 5 200 (Wire.encodeFields capabilitiesFields) 6).2.length == 2
#guard (pending.complete 5 404 "" 6).1.probingLegacy
#guard (pending.complete 5 404 "" 6).2.length == 1
#guard legacyAdvertisement "" == none
#guard legacyAdvertisement "USER\tu\tn\ts\tt\tr\tc\ta\tonline\t\nINVALID" == none
#guard legacyAdvertisement "USER\tu\tn\ts\tt\tr\tc\ta\tonline\t" == some ⟨[.v2], []⟩
def enabled : Gate := { advertisement := some published }
#guard enabled.permitsFrame (Wire.encode (.send "c" "i" "thread" "" "u" "b"))
#guard enabled.permitsFrame (Wire.encode (.postNew "p" "c" "i" "t" [] "u" "b"))
#guard enabled.permitsFrame (Wire.encode (.toggleReact "c" "m" "e" "u"))
#guard !(pending.complete 99 200 (Wire.encodeFields capabilitiesFields) 6).1.ready
#guard ((pending.complete 5 200 (Wire.encodeFields capabilitiesFields) 6).1.complete
  5 200 (Wire.encodeFields capabilitiesFields) 7).2.isEmpty
#guard !(enabled.prepare "https://new" [.httpGet 9 "https://new/api/bootstrap", .wsConnect 7 "/ws" ""]).1.ready
#guard (pending.complete 5 500 "" 6).2.isEmpty
#guard !(pending.complete 5 200 (Wire.encodeFields ["CAPS", "1", "lp1", ""]) 6).1.ready
#guard !((pending.complete 5 404 "" 6).1.complete 6 200 "INVALID" 7).1.ready
#guard ((pending.complete 5 404 "" 6).1.complete 6 200 "USER\tu\tn\ts\tt\tr\tc\ta\tonline\t" 7).1.ready
end Harbor.Contract
