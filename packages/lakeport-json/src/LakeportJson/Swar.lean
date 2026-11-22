/-!
# `LakeportJson.Swar` — 64-Bit Word-at-a-Time (SWAR) Scanners & RFC 3629 UTF-8 Validator

All 64-bit masks are constructed via `broadcastByte` bit-shifts from 8-bit constants (`< 256`)
so `wasm32` C codegen lowers every mask to pure unboxed `uint64_t` operations with zero heap bignums.
Kernel-reducible `Nat` definitions are paired with 100% safe, bounds-proved unboxed `USize` +
`ByteArray.uget` / `String.Internal.ugetUTF8Byte` implementations (`@[implemented_by]`, mirroring
Lean 4 `Init`) so `leanc -O3` emits register-only C loops with zero GMP checks while Lean's kernel
reduces theorems directly via `decide` / `rfl`.
-/

namespace LakeportJson

namespace Swar

/-- Total, panic-free byte lookup on `ByteArray` (returns `0` when out of bounds). -/
@[inline] private def byteAt (bs : ByteArray) (i : Nat) : UInt8 :=
  if h : i < bs.size then bs[i] else 0

/-! ## Unboxed `USize` Arithmetic & Bounds-Proof Lemmas (`0 sorry`, `wasm32` + 64-bit safe) -/

theorem usize_pred_lt {fuel : USize} (hf : ¬(fuel == 0) = true) :
    (fuel - 1).toNat < fuel.toNat := by
  have hNe : fuel ≠ 0 := by intro h; subst h; exact hf rfl
  have hPos : 0 < fuel.toNat := Nat.pos_of_ne_zero (fun h => hNe (USize.toNat_inj.mp h))
  have _hSz := USize.size_eq
  have h1Sz : 1 < USize.size := by omega
  have h1 : (1 : USize).toNat = 1 := USize.toNat_ofNat_of_lt h1Sz
  rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by omega)), h1]
  omega

theorem usize_step8 {i lim : USize} (hGe8 : 8 ≤ lim.toNat) (hi : i ≤ lim - 8) :
    lim.toNat - (i + 8).toNat < lim.toNat - i.toNat := by
  have _hSz := USize.size_eq
  have _hLimLt : lim.toNat < USize.size := USize.toNat_lt_size lim
  have h8Sz : 8 < USize.size := by omega
  have h8 : (8 : USize).toNat = 8 := USize.toNat_ofNat_of_lt h8Sz
  have _hSub : (lim - 8).toNat = lim.toNat - 8 := by
    rw [USize.toNat_sub_of_le]
    · omega
    · exact USize.le_iff_toNat_le.mpr (by omega)
  have _hiNat : i.toNat ≤ lim.toNat - 8 := by
    have := USize.le_iff_toNat_le.mp hi
    omega
  have _hEq : USize.size = 2 ^ System.Platform.numBits := rfl
  rw [USize.toNat_add, h8, Nat.mod_eq_of_lt (by omega)]
  omega

theorem usize_step1 {i lim : USize} (hi : i < lim) :
    lim.toNat - (i + 1).toNat < lim.toNat - i.toNat := by
  have _hSz := USize.size_eq
  have _hLimLt : lim.toNat < USize.size := USize.toNat_lt_size lim
  have h1Sz : 1 < USize.size := by omega
  have h1 : (1 : USize).toNat = 1 := USize.toNat_ofNat_of_lt h1Sz
  have _hiNat : i.toNat < lim.toNat := USize.lt_iff_toNat_lt.mp hi
  have _hEq : USize.size = 2 ^ System.Platform.numBits := rfl
  rw [USize.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]
  omega

theorem usize_add_lt_ba {i lim : USize} (k : Nat) {bs : ByteArray}
    (hLim : lim.toNat ≤ bs.size) (hGe8 : 8 ≤ lim.toNat) (hk : k < 8) (hi : i ≤ lim - 8) :
    (i + USize.ofNat k).toNat < bs.size := by
  have _hSz := USize.size_eq
  have _hLimLt : lim.toNat < USize.size := USize.toNat_lt_size lim
  have h8Sz : 8 < USize.size := by omega
  have hkSz : k < USize.size := by omega
  have _h8 : (8 : USize).toNat = 8 := USize.toNat_ofNat_of_lt h8Sz
  have _hSub : (lim - 8).toNat = lim.toNat - 8 := by
    rw [USize.toNat_sub_of_le]
    · omega
    · exact USize.le_iff_toNat_le.mpr (by omega)
  have _hiNat : i.toNat ≤ lim.toNat - 8 := by
    have := USize.le_iff_toNat_le.mp hi
    omega
  have h1 : (USize.ofNat k).toNat = k := USize.toNat_ofNat_of_lt hkSz
  have _hEq : USize.size = 2 ^ System.Platform.numBits := rfl
  rw [USize.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]
  omega

theorem usize_zero_lt_ba {i lim : USize} {bs : ByteArray}
    (hLim : lim.toNat ≤ bs.size) (hGe8 : 8 ≤ lim.toNat) (hi : i ≤ lim - 8) :
    i.toNat < bs.size := by
  have h0 := usize_add_lt_ba 0 hLim hGe8 (by decide) hi
  simpa using h0

theorem usize_add_lt_str {i lim : USize} (k : Nat) {s : String}
    (hLim : lim.toNat ≤ s.utf8ByteSize) (hGe8 : 8 ≤ lim.toNat) (hk : k < 8) (hi : i ≤ lim - 8) :
    (i + USize.ofNat k).toNat < s.utf8ByteSize := by
  have _hSz := USize.size_eq
  have _hLimLt : lim.toNat < USize.size := USize.toNat_lt_size lim
  have h8Sz : 8 < USize.size := by omega
  have hkSz : k < USize.size := by omega
  have _h8 : (8 : USize).toNat = 8 := USize.toNat_ofNat_of_lt h8Sz
  have _hSub : (lim - 8).toNat = lim.toNat - 8 := by
    rw [USize.toNat_sub_of_le]
    · omega
    · exact USize.le_iff_toNat_le.mpr (by omega)
  have _hiNat : i.toNat ≤ lim.toNat - 8 := by
    have := USize.le_iff_toNat_le.mp hi
    omega
  have h1 : (USize.ofNat k).toNat = k := USize.toNat_ofNat_of_lt hkSz
  have _hEq : USize.size = 2 ^ System.Platform.numBits := rfl
  rw [USize.toNat_add, h1, Nat.mod_eq_of_lt (by omega)]
  omega

theorem usize_zero_lt_str {i lim : USize} {s : String}
    (hLim : lim.toNat ≤ s.utf8ByteSize) (hGe8 : 8 ≤ lim.toNat) (hi : i ≤ lim - 8) :
    i.toNat < s.utf8ByteSize := by
  have h0 := usize_add_lt_str 0 hLim hGe8 (by decide) hi
  simpa using h0

/-! ## Core 64-Bit SWAR Bit-Parallel Lane Operations -/

/-- Replicate an 8-bit constant across all 8 lanes of a `UInt64` without large literals. -/
@[inline] def broadcastByte (b : UInt8) : UInt64 :=
  let u := b.toUInt64
  let u2 := u ||| (u <<< 8)
  let u4 := u2 ||| (u2 <<< 16)
  u4 ||| (u4 <<< 32)

/-- Read 8 bytes starting at `pos` in little-endian lane order (`pos + 8 ≤ bs.size`). -/
@[inline] def readWord64LE (bs : ByteArray) (pos : Nat) : UInt64 :=
  ((byteAt bs pos)).toUInt64 |||
  (((byteAt bs (pos + 1))).toUInt64 <<< 8) |||
  (((byteAt bs (pos + 2))).toUInt64 <<< 16) |||
  (((byteAt bs (pos + 3))).toUInt64 <<< 24) |||
  (((byteAt bs (pos + 4))).toUInt64 <<< 32) |||
  (((byteAt bs (pos + 5))).toUInt64 <<< 40) |||
  (((byteAt bs (pos + 6))).toUInt64 <<< 48) |||
  (((byteAt bs (pos + 7))).toUInt64 <<< 56)

/-- True iff at least one byte lane of `w` equals `0x00` (Mycroft test). -/
@[inline] def hasZeroByte (w : UInt64) : Bool :=
  let lo01 := broadcastByte 0x01
  let hi80 := broadcastByte 0x80
  (((w - lo01) &&& (~~~w)) &&& hi80) != 0

/-- True iff at least one byte lane of `w` equals `target`. -/
@[inline] def hasByte (w : UInt64) (target : UInt8) : Bool :=
  hasZeroByte (w ^^^ broadcastByte target)

/-- True iff at least one byte lane of `w` is strictly less than `bound` (valid for `bound ≤ 0x80`). -/
@[inline] def hasByteLt (w : UInt64) (bound : UInt8) : Bool :=
  let bMask := broadcastByte bound
  let hi80 := broadcastByte 0x80
  (((w - bMask) &&& (~~~w)) &&& hi80) != 0

/-- True iff `w` contains `"` (`0x22`) or `\` (`0x5C`). -/
@[inline] def wordHasQuoteOrBackslash (w : UInt64) : Bool :=
  hasByte w 0x22 || hasByte w 0x5C

/-- True iff `w` contains an ASCII control char (`< 0x20`), `"` (`0x22`), or `\` (`0x5C`). -/
@[inline] def wordNeedsStringStop (w : UInt64) : Bool :=
  hasByteLt w 0x20 || hasByte w 0x22 || hasByte w 0x5C

/-- True iff `w` consists exclusively of 7-bit ASCII bytes (`< 0x80`). -/
@[inline] def wordIsAscii (w : UInt64) : Bool :=
  (w &&& broadcastByte 0x80) == 0

/-- RFC 8259 whitespace predicate (`SP`, `HTAB`, `LF`, `CR`). -/
@[inline] def isWsByte (b : UInt8) : Bool :=
  b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09

/-! ## Unboxed `USize` Fast Primitives over `ByteArray` & `String` -/

@[inline] def ugetBA (bs : @& ByteArray) (lim i : USize) (hLim : lim.toNat ≤ bs.size) (hi : i < lim) : UInt8 :=
  bs.uget i (by have := USize.lt_iff_toNat_lt.mp hi; omega)

@[inline] def ugetS (s : @& String) (lim i : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) (hi : i < lim) : UInt8 :=
  String.Internal.ugetUTF8Byte s i (by have := USize.lt_iff_toNat_lt.mp hi; omega)

@[inline] def readWord8BA (bs : @& ByteArray) (lim i : USize)
    (hLim : lim.toNat ≤ bs.size) (hGe8 : 8 ≤ lim.toNat) (hi : i ≤ lim - 8) : UInt64 :=
  let b0 := (bs.uget i (usize_zero_lt_ba hLim hGe8 hi)).toUInt64
  let b1 := (bs.uget (i + 1) (usize_add_lt_ba 1 hLim hGe8 (by decide) hi)).toUInt64
  let b2 := (bs.uget (i + 2) (usize_add_lt_ba 2 hLim hGe8 (by decide) hi)).toUInt64
  let b3 := (bs.uget (i + 3) (usize_add_lt_ba 3 hLim hGe8 (by decide) hi)).toUInt64
  let b4 := (bs.uget (i + 4) (usize_add_lt_ba 4 hLim hGe8 (by decide) hi)).toUInt64
  let b5 := (bs.uget (i + 5) (usize_add_lt_ba 5 hLim hGe8 (by decide) hi)).toUInt64
  let b6 := (bs.uget (i + 6) (usize_add_lt_ba 6 hLim hGe8 (by decide) hi)).toUInt64
  let b7 := (bs.uget (i + 7) (usize_add_lt_ba 7 hLim hGe8 (by decide) hi)).toUInt64
  ((b0 ||| (b1 <<< 8)) ||| ((b2 <<< 16) ||| (b3 <<< 24))) |||
  (((b4 <<< 32) ||| (b5 <<< 40)) ||| ((b6 <<< 48) ||| (b7 <<< 56)))

@[inline] def readWord8Str (s : @& String) (lim i : USize)
    (hLim : lim.toNat ≤ s.utf8ByteSize) (hGe8 : 8 ≤ lim.toNat) (hi : i ≤ lim - 8) : UInt64 :=
  let b0 := (String.Internal.ugetUTF8Byte s i (usize_zero_lt_str hLim hGe8 hi)).toUInt64
  let b1 := (String.Internal.ugetUTF8Byte s (i + 1) (usize_add_lt_str 1 hLim hGe8 (by decide) hi)).toUInt64
  let b2 := (String.Internal.ugetUTF8Byte s (i + 2) (usize_add_lt_str 2 hLim hGe8 (by decide) hi)).toUInt64
  let b3 := (String.Internal.ugetUTF8Byte s (i + 3) (usize_add_lt_str 3 hLim hGe8 (by decide) hi)).toUInt64
  let b4 := (String.Internal.ugetUTF8Byte s (i + 4) (usize_add_lt_str 4 hLim hGe8 (by decide) hi)).toUInt64
  let b5 := (String.Internal.ugetUTF8Byte s (i + 5) (usize_add_lt_str 5 hLim hGe8 (by decide) hi)).toUInt64
  let b6 := (String.Internal.ugetUTF8Byte s (i + 6) (usize_add_lt_str 6 hLim hGe8 (by decide) hi)).toUInt64
  let b7 := (String.Internal.ugetUTF8Byte s (i + 7) (usize_add_lt_str 7 hLim hGe8 (by decide) hi)).toUInt64
  ((b0 ||| (b1 <<< 8)) ||| ((b2 <<< 16) ||| (b3 <<< 24))) |||
  (((b4 <<< 32) ||| (b5 <<< 40)) ||| ((b6 <<< 48) ||| (b7 <<< 56)))

def scanSafeWordsBA (bs : @& ByteArray) (lim stop8 i : USize)
    (hLim : lim.toNat ≤ bs.size) (hGe8 : 8 ≤ lim.toNat) (hStop8 : stop8 = lim - 8) : USize :=
  if hi : i ≤ stop8 then
    have hi' : i ≤ lim - 8 := hStop8 ▸ hi
    if !wordNeedsStringStop (readWord8BA bs lim i hLim hGe8 hi') then
      scanSafeWordsBA bs lim stop8 (i + 8) hLim hGe8 hStop8
    else i
  else i
termination_by lim.toNat - i.toNat
decreasing_by exact usize_step8 hGe8 hi'

def scanSafeTailBA (bs : @& ByteArray) (lim i : USize) (hLim : lim.toNat ≤ bs.size) : USize :=
  if hi : i < lim then
    let b := ugetBA bs lim i hLim hi
    if b ≥ 0x20 && b != 0x22 && b != 0x5C then
      scanSafeTailBA bs lim (i + 1) hLim
    else i
  else i
termination_by lim.toNat - i.toNat
decreasing_by exact usize_step1 hi

@[inline] def scanSafeRunBA (bs : @& ByteArray) (lim start : USize) (hLim : lim.toNat ≤ bs.size) : USize :=
  let p1 :=
    if hGe8 : 8 ≤ lim.toNat then
      scanSafeWordsBA bs lim (lim - 8) start hLim hGe8 rfl
    else start
  scanSafeTailBA bs lim p1 hLim

def scanSafeWordsStr (s : @& String) (lim stop8 i : USize)
    (hLim : lim.toNat ≤ s.utf8ByteSize) (hGe8 : 8 ≤ lim.toNat) (hStop8 : stop8 = lim - 8) : USize :=
  if hi : i ≤ stop8 then
    have hi' : i ≤ lim - 8 := hStop8 ▸ hi
    if !wordNeedsStringStop (readWord8Str s lim i hLim hGe8 hi') then
      scanSafeWordsStr s lim stop8 (i + 8) hLim hGe8 hStop8
    else i
  else i
termination_by lim.toNat - i.toNat
decreasing_by exact usize_step8 hGe8 hi'

def scanSafeTailStr (s : @& String) (lim i : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) : USize :=
  if hi : i < lim then
    let b := ugetS s lim i hLim hi
    if b ≥ 0x20 && b != 0x22 && b != 0x5C then
      scanSafeTailStr s lim (i + 1) hLim
    else i
  else i
termination_by lim.toNat - i.toNat
decreasing_by exact usize_step1 hi

@[inline] def scanSafeRunStr (s : @& String) (lim start : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) : USize :=
  let p1 :=
    if hGe8 : 8 ≤ lim.toNat then
      scanSafeWordsStr s lim (lim - 8) start hLim hGe8 rfl
    else start
  scanSafeTailStr s lim p1 hLim

def skipWsSlowBA (bs : @& ByteArray) (lim i : USize) (hLim : lim.toNat ≤ bs.size) : USize :=
  if hi : i < lim then
    if hGe8 : 8 ≤ lim.toNat then
      if hi8 : i ≤ lim - 8 then
        if readWord8BA bs lim i hLim hGe8 hi8 == broadcastByte 0x20 then
          skipWsSlowBA bs lim (i + 8) hLim
        else
          let b := ugetBA bs lim i hLim hi
          if isWsByte b then skipWsSlowBA bs lim (i + 1) hLim else i
      else
        let b := ugetBA bs lim i hLim hi
        if isWsByte b then skipWsSlowBA bs lim (i + 1) hLim else i
    else
      let b := ugetBA bs lim i hLim hi
      if isWsByte b then skipWsSlowBA bs lim (i + 1) hLim else i
  else i
termination_by lim.toNat - i.toNat
decreasing_by
  · exact usize_step8 hGe8 hi8
  · exact usize_step1 hi
  · exact usize_step1 hi
  · exact usize_step1 hi

/-- 2-instruction fast path for compact JSON (`b > 0x20`), falling back to 8-byte SWAR whitespace skip. -/
@[inline] def skipWsFastBA (bs : @& ByteArray) (lim i : USize) (hLim : lim.toNat ≤ bs.size) : USize :=
  if hi : i < lim then
    let b := ugetBA bs lim i hLim hi
    if b > 0x20 then i
    else if isWsByte b then skipWsSlowBA bs lim (i + 1) hLim
    else i
  else i

def skipWsSlowStr (s : @& String) (lim i : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) : USize :=
  if hi : i < lim then
    if hGe8 : 8 ≤ lim.toNat then
      if hi8 : i ≤ lim - 8 then
        if readWord8Str s lim i hLim hGe8 hi8 == broadcastByte 0x20 then
          skipWsSlowStr s lim (i + 8) hLim
        else
          let b := ugetS s lim i hLim hi
          if isWsByte b then skipWsSlowStr s lim (i + 1) hLim else i
      else
        let b := ugetS s lim i hLim hi
        if isWsByte b then skipWsSlowStr s lim (i + 1) hLim else i
    else
      let b := ugetS s lim i hLim hi
      if isWsByte b then skipWsSlowStr s lim (i + 1) hLim else i
  else i
termination_by lim.toNat - i.toNat
decreasing_by
  · exact usize_step8 hGe8 hi8
  · exact usize_step1 hi
  · exact usize_step1 hi
  · exact usize_step1 hi

@[inline] def skipWsFastStr (s : @& String) (lim i : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) : USize :=
  if hi : i < lim then
    let b := ugetS s lim i hLim hi
    if b > 0x20 then i
    else if isWsByte b then skipWsSlowStr s lim (i + 1) hLim
    else i
  else i

def skipDigitsBA (bs : @& ByteArray) (lim i : USize) (hLim : lim.toNat ≤ bs.size) : USize :=
  if hi : i < lim then
    let b := ugetBA bs lim i hLim hi
    if b - 0x30 < 10 then skipDigitsBA bs lim (i + 1) hLim else i
  else i
termination_by lim.toNat - i.toNat
decreasing_by exact usize_step1 hi

def skipDigitsStr (s : @& String) (lim i : USize) (hLim : lim.toNat ≤ s.utf8ByteSize) : USize :=
  if hi : i < lim then
    let b := ugetS s lim i hLim hi
    if b - 0x30 < 10 then skipDigitsStr s lim (i + 1) hLim else i
  else i
termination_by lim.toNat - i.toNat
decreasing_by exact usize_step1 hi

def accumDigitsU64Str (s : @& String) (stop i : USize) (acc : UInt64) (hStop : stop.toNat ≤ s.utf8ByteSize) : UInt64 :=
  if hi : i < stop then
    let b := ugetS s stop i hStop hi
    accumDigitsU64Str s stop (i + 1) (acc * 10 + (b - 0x30).toUInt64) hStop
  else acc
termination_by stop.toNat - i.toNat
decreasing_by exact usize_step1 hi

/-! ## Public `Nat`-Indexed Scanners (Kernel-Reducible + `@[implemented_by]` `USize` Fast Paths) -/

def scanSafeWordsLoop (bs : ByteArray) (fuel pos limit : Nat) : Nat :=
  match fuel with
  | 0 => pos
  | fuel + 1 =>
    if pos + 8 ≤ limit then
      if !wordNeedsStringStop (readWord64LE bs pos) then
        scanSafeWordsLoop bs fuel (pos + 8) limit
      else
        pos
    else
      pos

def scanSafeTailLoop (bs : ByteArray) (fuel pos limit : Nat) : Nat :=
  match fuel with
  | 0 => pos
  | fuel + 1 =>
    if pos < limit then
      let b := (byteAt bs pos)
      if b ≥ 0x20 && b != 0x22 && b != 0x5C then
        scanSafeTailLoop bs fuel (pos + 1) limit
      else
        pos
    else
      pos

@[inline] def scanSafeStringRunFast (bs : ByteArray) (start stop : Nat) : Nat :=
  let limit := Nat.min stop bs.size
  if start ≥ limit then
    limit
  else if _hFit : limit < USize.size then
    let limU : USize := USize.ofNat limit
    have hLim : limU.toNat ≤ bs.size :=
      Nat.le_trans USize.toNat_ofNat_le (Nat.min_le_right stop bs.size)
    (scanSafeRunBA bs limU (USize.ofNat start) hLim).toNat
  else
    let p1 := scanSafeWordsLoop bs ((limit - start) / 8) start limit
    scanSafeTailLoop bs (limit - p1) p1 limit

/--
SWAR scanner for unescaped string/serialization runs in `[start, stop)`.
Stops at the first byte `< 0x20`, `"` (`0x22`), or `\` (`0x5C`), or at `min stop bs.size`.
-/
@[implemented_by scanSafeStringRunFast, inline]
def scanSafeStringRun (bs : ByteArray) (start stop : Nat) : Nat :=
  let limit := Nat.min stop bs.size
  if start ≥ limit then
    limit
  else
    let p1 := scanSafeWordsLoop bs ((limit - start) / 8) start limit
    scanSafeTailLoop bs (limit - p1) p1 limit

def skipWhitespaceLoop (bs : ByteArray) (spaces8 : UInt64) (fuel pos limit : Nat) : Nat :=
  match fuel with
  | 0 => pos
  | fuel + 1 =>
    if pos + 8 ≤ limit && readWord64LE bs pos == spaces8 then
      skipWhitespaceLoop bs spaces8 fuel (pos + 8) limit
    else if pos < limit && isWsByte ((byteAt bs pos)) then
      skipWhitespaceLoop bs spaces8 fuel (pos + 1) limit
    else
      pos

@[inline] def skipWhitespaceFast (bs : ByteArray) (start stop : Nat) : Nat :=
  let limit := Nat.min stop bs.size
  if start ≥ limit then
    limit
  else if _hFit : limit < USize.size then
    let limU : USize := USize.ofNat limit
    have hLim : limU.toNat ≤ bs.size :=
      Nat.le_trans USize.toNat_ofNat_le (Nat.min_le_right stop bs.size)
    (skipWsFastBA bs limU (USize.ofNat start) hLim).toNat
  else
    skipWhitespaceLoop bs (broadcastByte 0x20) (limit - start) start limit

/-- Fast SWAR + byte-level RFC 8259 whitespace skipper over `[start, stop)`. -/
@[implemented_by skipWhitespaceFast, inline]
def skipWhitespace (bs : ByteArray) (start stop : Nat) : Nat :=
  let limit := Nat.min stop bs.size
  if start ≥ limit then
    limit
  else
    skipWhitespaceLoop bs (broadcastByte 0x20) (limit - start) start limit

@[inline] def isContByte (b : UInt8) : Bool :=
  (b &&& 0xC0) == 0x80

def validateUtf8Loop (bs : ByteArray) (fuel pos limit : Nat) : Option Nat :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    if pos ≥ limit then
      none
    else if pos + 8 ≤ limit && wordIsAscii (readWord64LE bs pos) then
      validateUtf8Loop bs fuel (pos + 8) limit
    else
      let b0 := (byteAt bs pos)
      if b0 < 0x80 then
        validateUtf8Loop bs fuel (pos + 1) limit
      else if 0xC2 ≤ b0 && b0 ≤ 0xDF then
        if pos + 1 < limit && isContByte ((byteAt bs (pos + 1))) then
          validateUtf8Loop bs fuel (pos + 2) limit
        else
          some pos
      else if b0 == 0xE0 then
        if pos + 2 < limit then
          let b1 := (byteAt bs (pos + 1))
          let b2 := (byteAt bs (pos + 2))
          if 0xA0 ≤ b1 && b1 ≤ 0xBF && isContByte b2 then
            validateUtf8Loop bs fuel (pos + 3) limit
          else
            some pos
        else
          some pos
      else if (0xE1 ≤ b0 && b0 ≤ 0xEC) || (0xEE ≤ b0 && b0 ≤ 0xEF) then
        if pos + 2 < limit && isContByte ((byteAt bs (pos + 1))) && isContByte ((byteAt bs (pos + 2))) then
          validateUtf8Loop bs fuel (pos + 3) limit
        else
          some pos
      else if b0 == 0xED then
        if pos + 2 < limit then
          let b1 := (byteAt bs (pos + 1))
          let b2 := (byteAt bs (pos + 2))
          if 0x80 ≤ b1 && b1 ≤ 0x9F && isContByte b2 then
            validateUtf8Loop bs fuel (pos + 3) limit
          else
            some pos
        else
          some pos
      else if b0 == 0xF0 then
        if pos + 3 < limit then
          let b1 := (byteAt bs (pos + 1))
          let b2 := (byteAt bs (pos + 2))
          let b3 := (byteAt bs (pos + 3))
          if 0x90 ≤ b1 && b1 ≤ 0xBF && isContByte b2 && isContByte b3 then
            validateUtf8Loop bs fuel (pos + 4) limit
          else
            some pos
        else
          some pos
      else if 0xF1 ≤ b0 && b0 ≤ 0xF3 then
        if pos + 3 < limit && isContByte ((byteAt bs (pos + 1))) &&
            isContByte ((byteAt bs (pos + 2))) && isContByte ((byteAt bs (pos + 3))) then
          validateUtf8Loop bs fuel (pos + 4) limit
        else
          some pos
      else if b0 == 0xF4 then
        if pos + 3 < limit then
          let b1 := (byteAt bs (pos + 1))
          let b2 := (byteAt bs (pos + 2))
          let b3 := (byteAt bs (pos + 3))
          if 0x80 ≤ b1 && b1 ≤ 0x8F && isContByte b2 && isContByte b3 then
            validateUtf8Loop bs fuel (pos + 4) limit
          else
            some pos
        else
          some pos
      else
        some pos

/--
SWAR-accelerated RFC 3629 UTF-8 validator over `[start, stop)`.
Returns `none` if valid UTF-8, or `some badOffset` pointing to the first invalid sequence.
-/
@[inline] def validateUtf8Slice (bs : ByteArray) (start stop : Nat) : Option Nat :=
  let limit := Nat.min stop bs.size
  if start ≥ limit then none
  else validateUtf8Loop bs (limit - start) start limit

/-- C-runtime fast-path UTF-8 check (`lean_string_validate_utf8`), locating exact `badOffset` on cold error path. -/
@[inline] def validateUtf8Fast (bs : ByteArray) : Option Nat :=
  if bs.IsValidUTF8 then none
  else validateUtf8Slice bs 0 bs.size

/-- Validate an entire `ByteArray` as strict RFC 3629 UTF-8. -/
@[implemented_by validateUtf8Fast, inline]
def validateUtf8 (bs : ByteArray) : Option Nat :=
  validateUtf8Slice bs 0 bs.size

end Swar

end LakeportJson
