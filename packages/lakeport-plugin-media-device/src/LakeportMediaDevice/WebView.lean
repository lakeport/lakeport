import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportMediaDevice.WebView` — Embedded WebView Surface & Bidirectional `postMessage` Bridge

Typed Lakeport plugin + `<native-view>` contract (`dev.lakeport.media.webview`) backed by:
- iOS / macOS: `WKWebView` + `WKScriptMessageHandler` (`window.webkit.messageHandlers.lakeport.postMessage`)
- Android: `android.webkit.WebView` + `@JavascriptInterface` (`window.LakeportBridge.postMessage`)
- Linux: WebKitGTK 6.0 (`dlopen("libwebkitgtk-6.0.so.4")`) + `WebKitUserContentManager` script message handler
- Windows: WebView2 (`WebView2Loader.dll` / `ICoreWebView2`) + `window.chrome.webview.postMessage`
- Web: Sandboxed `<iframe>` (`sandbox="allow-scripts allow-same-origin"`) + `window.postMessage` origin verification
-/
namespace LakeportMediaDevice.WebView
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.media-device"
def viewType : String := "dev.lakeport.media.webview"
def messageEvent : String := "webview.messages.v1"

structure Capabilities where
  available : Bool
  backend : String
  bidirectionalPostMessage : Bool := true
  evalJavascript : Bool := true
  note : String := ""
  deriving Repr, DecidableEq, Inhabited

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  let avail ← (j.getObjValAs? Bool "available").toOption
  let backend := (j.getObjValAs? String "backend").toOption.getD "unknown"
  let pm := (j.getObjValAs? Bool "bidirectionalPostMessage").toOption.getD true
  let ev := (j.getObjValAs? Bool "evalJavascript").toOption.getD true
  let note := (j.getObjValAs? String "note").toOption.getD ""
  some { available := avail, backend, bidirectionalPostMessage := pm, evalJavascript := ev, note }

def capabilitiesMethod : PluginMethod Unit Capabilities :=
  ⟨pluginId, "webview.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

def hasPrefixChars (pfx s : List Char) : Bool :=
  match pfx, s with
  | [], _ => true
  | _ :: _, [] => false
  | p :: ps, c :: cs => p == c && hasPrefixChars ps cs

def isAsciiLowerHexUrlSchemeSafe (url : String) : Bool :=
  let cs := url.toList
  let low := cs.map (fun c => if 'A' ≤ c && c ≤ 'Z' then Char.ofNat (c.toNat + 32) else c)
  (hasPrefixChars "https://".toList low && cs.length > 8) ||
  (hasPrefixChars "http://".toList low && cs.length > 7)

/-- Strict navigation URL admission: allows only `https://` and `http://` (blocks `javascript:`, `file://`, `data:`). -/
def validNavigationUrl (url : String) : Bool :=
  url.utf8ByteSize ≤ 8192 && isAsciiLowerHexUrlSchemeSafe url &&
  url.toList.all (fun c => c.toNat ≥ 32 && c.toNat != 127)

/-- Verify a postMessage origin against an explicit allowlist (empty allowlist denies all remote origins). -/
def originAllowed (allowlist : List String) (origin : String) : Bool :=
  !origin.isEmpty && allowlist.contains origin

theorem webview_rejects_javascript_scheme : validNavigationUrl "javascript:alert(1)" = false := by decide
theorem webview_rejects_file_scheme : validNavigationUrl "file:///etc/passwd" = false := by decide
theorem webview_rejects_data_scheme : validNavigationUrl "data:text/html,<script>1</script>" = false := by decide
theorem webview_accepts_https : validNavigationUrl "https://lakeport.dev/docs" = true := by decide
theorem origin_allowlist_denies_unlisted :
    originAllowed ["https://app.lakeport.dev"] "https://evil.example" = false := by decide
theorem origin_allowlist_permits_listed :
    originAllowed ["https://app.lakeport.dev"] "https://app.lakeport.dev" = true := by decide

inductive Source where
  | url (href : String)
  | html (content : String) (baseUrl : Option String := none)
  deriving Repr, DecidableEq, Inhabited

def Source.valid : Source → Bool
  | .url u => validNavigationUrl u
  | .html h base =>
      h.utf8ByteSize ≤ 524288 &&
      match base with
      | none => true
      | some b => validNavigationUrl b

structure Props where
  viewId : String
  source : Source
  allowedOrigins : List String := []
  javaScriptEnabled : Bool := true
  deriving Repr, DecidableEq, Inhabited

def Props.valid (p : Props) : Bool :=
  !p.viewId.isEmpty && p.viewId.length ≤ 64 && p.source.valid

def Props.encode (p : Props) : String :=
  let srcFields := match p.source with
    | .url u => [("kind", toJson "url"), ("url", toJson u)]
    | .html h b =>
        [("kind", toJson "html"), ("html", toJson h)] ++
        (match b with | none => [] | some bu => [("baseUrl", toJson bu)])
  (Json.mkObj ([
    ("schema", toJson "lakeport.media.webview.props/1"),
    ("viewId", toJson p.viewId),
    ("allowedOrigins", toJson p.allowedOrigins),
    ("javaScriptEnabled", toJson p.javaScriptEnabled)
  ] ++ srcFields)).compress

structure PostMessageRequest where
  viewId : String
  channel : String := "default"
  payloadJson : String
  targetOrigin : String := "*"
  deriving Repr, DecidableEq, Inhabited

def PostMessageRequest.valid (r : PostMessageRequest) : Bool :=
  !r.viewId.isEmpty && r.viewId.length ≤ 64 &&
  !r.channel.isEmpty && r.channel.length ≤ 64 &&
  r.payloadJson.utf8ByteSize ≤ 262144

structure IncomingMessage where
  viewId : String
  origin : String
  channel : String
  payloadJson : String
  deriving Repr, DecidableEq, Inhabited

def decodeIncomingMessage (raw : String) : Option IncomingMessage := do
  let j ← (Json.parse raw).toOption
  let viewId ← (j.getObjValAs? String "viewId").toOption
  let origin := (j.getObjValAs? String "origin").toOption.getD ""
  let channel := (j.getObjValAs? String "channel").toOption.getD "default"
  let payloadJson ← (j.getObjValAs? String "payloadJson").toOption
  some { viewId, origin, channel, payloadJson }

def navigateChecked (cap : Capabilities) (p : Props) : Except PluginError String :=
  if !cap.available then
    .error ⟨.unavailable, "WebView backend unavailable on host"⟩
  else if !p.valid then
    .error ⟨.invalidArgs, "invalid WebView props or disallowed URL scheme"⟩
  else
    .ok p.encode

theorem webview_unnegotiated_rejects (p : Props) :
    navigateChecked { available := false, backend := "none" } p =
      .error ⟨.unavailable, "WebView backend unavailable on host"⟩ := rfl

def navigateMethod : PluginMethod Props Bool :=
  ⟨pluginId, "webview.navigate.v1", Props.encode,
   fun s => if s == "1" || s == "true" then some true else some false⟩

def postMessageMethod : PluginMethod PostMessageRequest Bool :=
  ⟨pluginId, "webview.postMessage.v1",
   fun r => (Json.mkObj [
     ("schema", toJson "lakeport.media.webview.postMessage/1"),
     ("viewId", toJson r.viewId),
     ("channel", toJson r.channel),
     ("payloadJson", toJson r.payloadJson),
     ("targetOrigin", toJson r.targetOrigin)
   ]).compress,
   fun s => if s == "1" || s == "true" then some true else some false⟩

def evalMethod : PluginMethod (String × String) String :=
  ⟨pluginId, "webview.eval.v1",
   fun (vid, script) => (Json.mkObj [
     ("schema", toJson "lakeport.media.webview.eval/1"),
     ("viewId", toJson vid),
     ("script", toJson script)
   ]).compress,
   some⟩

def messagesStream : PluginStream String IncomingMessage :=
  ⟨pluginId, messageEvent,
   fun vid => (Json.mkObj [("viewId", toJson vid)]).compress,
   decodeIncomingMessage⟩

end LakeportMediaDevice.WebView
