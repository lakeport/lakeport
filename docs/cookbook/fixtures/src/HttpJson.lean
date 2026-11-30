import LakeportEffects
import LakeportJson
/-! Cookbook fixture for `docs/cookbook/http-json.md`. -/
namespace Cookbook.HttpJson
open LakeportEffects LakeportJson

structure Post where
  id : Nat
  title : String
  deriving DecidableEq, Repr, Inhabited

instance : FromJson Post where
  fromJson j := do
    let id ← j.fieldAs Nat "id"
    let title ← j.fieldAs String "title"
    pure { id, title }

instance : ToJson Post where
  toJson p := Json.mkObj [("id", toJson p.id), ("title", toJson p.title)]

structure FetchState where
  idGen : EffectIdGen := EffectIdGen.init
  pendingReqId : Option Nat := none
  posts : List Post := []
  error : Option String := none
  deriving DecidableEq, Repr, Inhabited

-- Start a GET request with custom headers via `EffectIdGen.httpRequest`
def fetchPosts (s : FetchState) (token : String) : FetchState × List Lakeport.Signals.Term :=
  let headers := [("Accept", "application/json"), ("Authorization", "Bearer " ++ token)]
  let (req, idGen') := s.idGen.httpRequest .get "/api/posts" headers ""
  ({ s with idGen := idGen', pendingReqId := some req.reqId, error := none }, [req.toTerm])

-- Create a resource via `EffectIdGen.httpPost` (sets `Content-Type: application/json` on web)
def createPost (s : FetchState) (post : Post) : FetchState × List Lakeport.Signals.Term :=
  let (req, idGen') := s.idGen.httpPost "/api/posts" (encodeJson post)
  ({ s with idGen := idGen', pendingReqId := some req.reqId, error := none }, [req.toTerm])

-- Handle inbound `EffectResp` delivered on `EFFECT_RESPONSE_ID` (5)
def handleEffect (s : FetchState) (resp : EffectResp) : FetchState :=
  match resp with
  | .httpResponse reqId status _headers body
  | .httpResult reqId status body =>
    if s.pendingReqId != some reqId then s
    else if status == 0 then
      { s with pendingReqId := none, error := some ("network error: " ++ body) }
    else if status >= 200 && status < 300 then
      match decodeJson (α := List Post) body with
      | .ok posts => { s with pendingReqId := none, posts := posts, error := none }
      | .error err => { s with pendingReqId := none, error := some (toString err) }
    else
      { s with pendingReqId := none, error := some s!"HTTP {status}: {body}" }
  | _ => s

end Cookbook.HttpJson
