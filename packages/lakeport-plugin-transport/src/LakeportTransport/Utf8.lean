/-! Incremental replacement UTF8 decoder for bounded transport chunks. State holds
only the current scalar's prefix, never the entire undecoded response. The byte
which breaks a prefix is processed again as a new leading byte. BOM handling is
left to the consuming protocol (EventSource strips only the initial scalar). -/
namespace LakeportTransport.Utf8
structure Decoder where
  codePoint : Nat := 0
  needed : Nat := 0
  seen : Nat := 0
  lower : Nat := 128
  upper : Nat := 191
  deriving Repr, DecidableEq, Inhabited

private def lead (b : Nat) : Decoder × List Char :=
  if b < 128 then ({}, [Char.ofNat b])
  else if 194 ≤ b && b ≤ 223 then ({ codePoint := b % 32, needed := 1 }, [])
  else if 224 ≤ b && b ≤ 239 then
    ({ codePoint := b % 16, needed := 2,
       lower := if b == 224 then 160 else 128,
       upper := if b == 237 then 159 else 191 }, [])
  else if 240 ≤ b && b ≤ 244 then
    ({ codePoint := b % 8, needed := 3,
       lower := if b == 240 then 144 else 128,
       upper := if b == 244 then 143 else 191 }, [])
  else ({}, ['\uFFFD'])

/-- At most two scalars per input byte, including replacement and reprocessing. -/
def byte (s : Decoder) (b : UInt8) : Decoder × List Char :=
  let n := b.toNat
  if s.needed == 0 then lead n
  else if n < s.lower || n > s.upper then
    let (next, chars) := lead n
    (next, '\uFFFD' :: chars)
  else
    let cp := s.codePoint * 64 + n % 64
    if s.seen + 1 == s.needed then ({}, [Char.ofNat cp])
    else ({ s with codePoint := cp, seen := s.seen + 1, lower := 128, upper := 191 }, [])

def feed (s : Decoder) (bytes : ByteArray) : Decoder × String := Id.run do
  let mut state := s
  let mut out := []
  for b in bytes.data do
    let (next, chars) := byte state b
    state := next
    for c in chars do out := c :: out
  return (state, String.ofList out.reverse)

/-- A truncated prefix at EOF contributes one replacement, then resets. -/
def finish (s : Decoder) : Decoder × String :=
  ({}, if s.needed == 0 then "" else "\uFFFD")

theorem finish_resets (s : Decoder) : (finish s).1 = {} := rfl
example : (feed {} (ByteArray.mk #[0xE0,0x80,0x41])).2 = "\uFFFD\uFFFDA" := by decide
example : (feed (feed {} (ByteArray.mk #[0xF0,0x9F])).1 (ByteArray.mk #[0x98,0x80])).2 = "😀" := by decide
end LakeportTransport.Utf8
