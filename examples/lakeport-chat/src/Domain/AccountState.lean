import LakeportEffects.Types

namespace Harbor.Account
open LakeportEffects

/-- Only sanitized platform outcomes enter app state. Secrets never cross this boundary. -/
structure State where
  pending : Option Nat := none
  status : String := "Credential storage not checked"
  deriving DecidableEq, Repr

def successText (value : String) : String :=
  if value == "stored" then "Credential saved on this device"
  else if value == "absent" then "No credential saved on this device"
  else if value == "none" then "No verified store entitlements"
  else if value == "pending" then "Purchase pending; reconcile before retrying"
  else "Invalid platform response; no success reported"

def rejectText (code : PluginErrorCode) : String :=
  if code == .cancelled then "Cancelled; no completed change reported"
  else if code == .invalidArgs then "Use an HTTPS endpoint origin without a path"
  else if code == .permissionDenied then "Platform access denied"
  else "Platform capability unavailable; no success reported"

/-- One matching response clears the request. Other IDs cannot replace visible state. -/
def settle (s : State) (id : Nat) (outcome : Except PluginErrorCode String) : State :=
  if s.pending == some id then
    { pending := none, status := match outcome with | .ok value => successText value | .error code => rejectText code }
  else s

theorem stale_preserves (s : State) (id : Nat) (outcome : Except PluginErrorCode String)
    (h : s.pending != some id) : settle s id outcome = s := by
  simp [settle] at *
  simp_all

theorem settled_clears (s : State) (id : Nat) (outcome : Except PluginErrorCode String)
    (h : s.pending = some id) : (settle s id outcome).pending = none := by simp [settle, h]

theorem cancellation_no_success (s : State) (id : Nat) (h : s.pending = some id) :
    (settle s id (.error .cancelled)).status = "Cancelled; no completed change reported" := by
  simp [settle, h, rejectText]

theorem productive_saved (id : Nat) :
    (settle { pending := some id } id (.ok "stored")).status = "Credential saved on this device" := by
  simp [settle, successText]

/-- A status from one endpoint must not badge another endpoint's credential. -/
def statusForEndpoint (expected current status : String) : String :=
  if expected == current then status else "Credential storage not checked for this endpoint"

theorem changed_endpoint_unchecked (expected current status : String) (h : expected ≠ current) :
    statusForEndpoint expected current status = "Credential storage not checked for this endpoint" := by
  simp [statusForEndpoint, h]

end Harbor.Account
