/-! Additive attachment protocol; old message contracts are unchanged. Both frontend
and backend import these decisions before a server advertises this capability. -/
namespace Harbor.Contract.AttachmentsV1
def capability : String := "harbor-attachments.v1"
-- Bound for the current 65536-byte effect codec, including base64 and metadata.
def maxBytes : Nat := 32768
def safeId (s : String) : Bool :=
  s != "capabilities" && !s.isEmpty && s.length ≤ 96 && s.toList.all (fun c =>
    (c.isAlphanum && c.toNat < 128) || c == '-' || c == '_')
def safeMime (s : String) : Bool :=
  !s.isEmpty && s.utf8ByteSize ≤ 128 && s.toList.all (fun c =>
    (c.isAlphanum && c.toNat < 128) || c == '/' || c == '-' || c == '.' || c == '+')

def admitted (cap : String) (id mime : String) (bytes : Nat) : Bool :=
  cap == capability && safeId id && safeMime mime && bytes ≤ maxBytes

theorem admission_bounds {cap id mime : String} {bytes : Nat}
    (h : admitted cap id mime bytes = true) : bytes ≤ maxBytes := by
  simp [admitted] at h
  exact h.2

theorem legacy_unavailable (id mime : String) (bytes : Nat) : admitted "" id mime bytes = false := by
  simp [admitted, capability]
example : admitted capability "draft-1" "image/png" 64 = true := by decide
example : admitted capability "../other" "image/png" 64 = false := by decide
end Harbor.Contract.AttachmentsV1
