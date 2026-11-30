# HTTP and JSON requests (`http-json`)

Make outbound HTTP requests from a `StyledApp` with `LakeportEffects` and decode response bodies with `LakeportJson`. Requests are emitted as `Lakeport.Signals.Term` commands and replies arrive on inbound named message `LakeportEffects.EFFECT_RESPONSE_ID` (`5`).

## API

- `LakeportEffects.EffectIdGen` (`EffectIdGen.init`, `httpGet`, `httpPost`, `httpRequest`, `httpStream`, `httpCancel`)
- `LakeportEffects.EffectReq` (`httpGet`, `httpPost`, `httpRequest`, `httpStream`, `httpCancel`, `EffectReq.reqId`, `EffectReq.toTerm`)
- `LakeportEffects.HttpMethod` (`.get`, `.post`, `.put`, `.patch`, `.delete`, `.head`, `.options`)
- `LakeportEffects.EffectResp` (`httpResult`, `httpResponse`, `httpStreamChunk`, `httpStreamEnd`, `httpCancelled`)
- `LakeportEffects.EffectReq.withFallbackCommandImage` (plug into `StyledApp.commandImage`)
- `LakeportEffects.decodeEffectNamed?` (plug into `StyledApp.decodeNamed`)
- `LakeportJson.encodeJson`, `LakeportJson.decodeJson`, `LakeportJson.ToJson`, `LakeportJson.FromJson`

`lakeport-effects` and `lakeport-json` are built-in SDK packages; import `LakeportEffects` and `LakeportJson` directly without adding `[[require]]` entries.

## Minimal example

Checked by: `docs/cookbook/fixtures/src/HttpJson.lean`

```lean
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
```

## Units, limits, and edge cases

- `httpGet` and `httpPost` reply with `EffectResp.httpResult reqId status body`; `httpRequest` replies with `EffectResp.httpResponse reqId status headers body`.
- On web (`packages/lakeport-cli/web-runtime/boot.mjs`), `httpPost` automatically sends `Content-Type: application/json`; `httpRequest` sends only the headers you pass and omits the request body for `GET`/`HEAD` or empty bodies.
- Network/transport failures deliver `status = 0` with the error message string in `body`.
- HTTP bodies are UTF-8 text (`String`); binary HTTP and multipart helpers are not provided by `EffectReq.httpRequest`. Passing base64 sends that text literally.
- `httpCancel` aborts locally (`AbortController` on web) and returns `EffectResp.httpCancelled`; it does not prove the server did not execute a write.
- Outbound/inbound LPDT effect payload cap is `LakeportEffects.effectLimits.maxBytes = 1048576` (1 MiB), and `StyledApp.profile` defaults to 4 commands / 512 total bytes per step — raise `StyledApp.profile` before sending larger JSON POST bodies.

## See also

- `lakeport docs json-codec` (`LakeportJson.ToJson`, `LakeportJson.FromJson`)
- `lakeport docs effect-limits` (`LakeportEffects.effectLimits`, `Lakeport.Web.Session2.Profile`)
- `lakeport docs outbox` (`LakeportEffects.Outbox`)
- `lakeport docs command-limits`
