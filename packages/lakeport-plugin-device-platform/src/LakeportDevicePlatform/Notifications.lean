import LakeportEffects.Plugin
import LakeportJson.Codec
/-!
# `LakeportDevicePlatform.Notifications` — Local & Push Notifications
-/
namespace LakeportDevicePlatform.Notifications
open LakeportEffects LakeportJson

def pluginId : String := "dev.lakeport.device-platform"

structure Capabilities where
  localAvailable : Bool
  pushAvailable : Bool
  permissionStatus : String := "unavailable"
  backend : String := "unavailable"
  note : String := ""
  deriving Repr, DecidableEq, Inhabited

def decodeCapabilities (raw : String) : Option Capabilities := do
  let j ← (Json.parse raw).toOption
  some {
    localAvailable := (j.getObjValAs? Bool "localAvailable").toOption.getD false,
    pushAvailable := (j.getObjValAs? Bool "pushAvailable").toOption.getD false,
    permissionStatus := (j.getObjValAs? String "permissionStatus").toOption.getD "unavailable",
    backend := (j.getObjValAs? String "backend").toOption.getD "unavailable",
    note := (j.getObjValAs? String "note").toOption.getD ""
  }

structure LocalNotificationRequest where
  id : String
  title : String
  body : String
  delayMs : Nat := 0
  channelId : String := "default"
  dataJson : Option String := none
  deriving Repr, DecidableEq, Inhabited

def LocalNotificationRequest.valid (r : LocalNotificationRequest) : Bool :=
  !r.id.isEmpty && r.id.length ≤ 128 &&
  !r.title.isEmpty && r.title.length ≤ 256 &&
  r.body.length ≤ 2048

structure PushRegistration where
  token : String
  provider : String
  deriving Repr, DecidableEq, Inhabited

def decodePushRegistration (raw : String) : Option PushRegistration := do
  let j ← (Json.parse raw).toOption
  let token ← (j.getObjValAs? String "token").toOption
  let provider := (j.getObjValAs? String "provider").toOption.getD "unknown"
  some { token, provider }

structure NotificationEvent where
  kind : String
  id : String
  title : String := ""
  body : String := ""
  dataJson : Option String := none
  deriving Repr, DecidableEq, Inhabited

def decodeNotificationEvent (raw : String) : Option NotificationEvent := do
  let j ← (Json.parse raw).toOption
  let kind ← (j.getObjValAs? String "kind").toOption
  let id := (j.getObjValAs? String "id").toOption.getD ""
  let title := (j.getObjValAs? String "title").toOption.getD ""
  let body := (j.getObjValAs? String "body").toOption.getD ""
  let dataJson := (j.getObjValAs? (Option String) "dataJson").toOption.join
  some { kind, id, title, body, dataJson }

def capabilitiesMethod : PluginMethod Unit Capabilities :=
  ⟨pluginId, "notifications.capabilities.v1", fun _ => "{}", decodeCapabilities⟩

def scheduleLocalMethod : PluginMethod LocalNotificationRequest Unit :=
  ⟨pluginId, "notifications.scheduleLocal.v1",
   fun r =>
     let base : List (String × Json) := [
       ("id", toJson r.id),
       ("title", toJson r.title),
       ("body", toJson r.body),
       ("delayMs", toJson r.delayMs),
       ("channelId", toJson r.channelId)
     ]
     let all := match r.dataJson with
       | some d => base ++ [("dataJson", toJson d)]
       | none => base
     (Json.mkObj all).compress,
   fun _ => some ()⟩

def cancelLocalMethod : PluginMethod String Unit :=
  ⟨pluginId, "notifications.cancelLocal.v1",
   fun id => (Json.mkObj [("id", toJson id)]).compress,
   fun _ => some ()⟩

def cancelAllLocalMethod : PluginMethod Unit Unit :=
  ⟨pluginId, "notifications.cancelAllLocal.v1", fun _ => "{}", fun _ => some ()⟩

def registerPushMethod : PluginMethod Unit PushRegistration :=
  ⟨pluginId, "notifications.registerPush.v1", fun _ => "{}", decodePushRegistration⟩

def eventsStream : PluginStream Unit NotificationEvent :=
  ⟨pluginId, "notifications.events.v1", fun _ => "{}", decodeNotificationEvent⟩

theorem empty_notification_id_invalid :
    ({ id := "", title := "Hi", body := "Body" : LocalNotificationRequest }).valid = false := by decide

theorem valid_notification_request :
    ({ id := "n1", title := "Hi", body := "Body" : LocalNotificationRequest }).valid = true := by decide

end LakeportDevicePlatform.Notifications
