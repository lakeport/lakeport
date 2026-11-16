import LakeportXml.Types
/-!
# `LakeportXml.Swar` — 64-Bit Word-at-a-Time (`UInt64`) SWAR XML Scanners & UTF-8 Validator

Pure Lean 4 `Init` only (`0 sorry`, `0 axiom`, `0 unsafe`, `0 partial`, `0 Float`).
All loops terminate structurally on `Nat` fuel so every scanner reduces natively in Lean's kernel
via `rfl` AND compiles to a tight register `goto` loop in C / Wasm32.
-/
namespace LakeportXml.Swar

/-- Broadcast an 8-bit byte across all 8 lanes of a 64-bit `UInt64` word via shifts. -/
@[inline] def broadcastByte (b : UInt8) : UInt64 :=
  let u := b.toUInt64
  let u2 := u ||| (u <<< 8)
  let u4 := u2 ||| (u2 <<< 16)
  u4 ||| (u4 <<< 32)

/-- `0x0101010101010101` constructed without large integer literals. -/
@[inline] def loMask64 : UInt64 := broadcastByte 0x01

/-- `0x8080808080808080` constructed without large integer literals. -/
@[inline] def hiMask64 : UInt64 := broadcastByte 0x80

/-- Exact Mycroft test: `true` iff at least one of the 8 bytes in `w` is `0x00`. -/
@[inline] def hasZeroByte (w : UInt64) : Bool :=
  ((w - loMask64) &&& (~~~w) &&& hiMask64) != 0

/-- `true` iff at least one byte of `w` equals `target` (given `mask = broadcastByte target`). -/
@[inline] def hasByteMask (w : UInt64) (mask : UInt64) : Bool :=
  hasZeroByte (w ^^^ mask)

/-- `true` iff at least one byte of `w` equals `target`. -/
@[inline] def hasByte (w : UInt64) (target : UInt8) : Bool :=
  hasZeroByte (w ^^^ broadcastByte target)

/-- Exact SWAR unsigned byte-less-than test for `limit ≤ 0x80` (`limitMask = broadcastByte limit`). -/
@[inline] def hasByteLtMask (w : UInt64) (limitMask : UInt64) : Bool :=
  ((w - limitMask) &&& (~~~w) &&& hiMask64) != 0

/-- `true` iff all 8 bytes of `w` are 7-bit ASCII (`< 0x80`). -/
@[inline] def isAsciiWord (w : UInt64) : Bool :=
  (w &&& hiMask64) == 0

/-- Load 8 bytes starting at `pos` as a little-endian `UInt64` using proven unchecked indexing. -/
@[inline] def readWord64Fast (b : ByteArray) (pos : Nat) (h : pos + 8 ≤ b.size) : UInt64 :=
  (b[pos]'(by omega)).toUInt64 |||
  ((b[pos + 1]'(by omega)).toUInt64 <<< 8) |||
  ((b[pos + 2]'(by omega)).toUInt64 <<< 16) |||
  ((b[pos + 3]'(by omega)).toUInt64 <<< 24) |||
  ((b[pos + 4]'(by omega)).toUInt64 <<< 32) |||
  ((b[pos + 5]'(by omega)).toUInt64 <<< 40) |||
  ((b[pos + 6]'(by omega)).toUInt64 <<< 48) |||
  ((b[pos + 7]'(by omega)).toUInt64 <<< 56)

/-! ## Single-Byte Delimiter SWAR Scanner -/

private def scanByteWordLoop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → UInt64 → Nat → Nat
  | 0, _, _, _, _, pos => pos
  | fuel + 1, b, limit, hlim, mask, pos =>
    if h8 : pos + 8 ≤ limit then
      let w := readWord64Fast b pos (Nat.le_trans h8 hlim)
      if hasByteMask w mask then
        pos
      else
        scanByteWordLoop fuel b limit hlim mask (pos + 8)
    else
      pos

private def scanByteTailLoop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → UInt8 → Nat → Nat
  | 0, _, limit, _, _, _ => limit
  | fuel + 1, b, limit, hlim, target, pos =>
    if h : pos < limit then
      if b[pos]'(Nat.lt_of_lt_of_le h hlim) == target then
        pos
      else
        scanByteTailLoop fuel b limit hlim target (pos + 1)
    else
      limit

/-- Scan `b[start..stop]` 8 bytes at a time for the first occurrence of `target` (or `min stop b.size`). -/
@[inline] def scanByteSwar (b : ByteArray) (start stop : Nat) (target : UInt8) : Nat :=
  if hlim : stop ≤ b.size then
    if start ≥ stop then stop
    else
      let p := scanByteWordLoop ((stop - start) / 8) b stop hlim (broadcastByte target) start
      scanByteTailLoop (stop - p) b stop hlim target p
  else
    let limit := b.size
    if start ≥ limit then limit
    else
      let p := scanByteWordLoop ((limit - start) / 8) b limit (Nat.le_refl _) (broadcastByte target) start
      scanByteTailLoop (limit - p) b limit (Nat.le_refl _) target p

/-! ## XML Text-Run SWAR Scanner (`'<'` and `'&'`) -/

private def scanTextWordLoop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → UInt64 → UInt64 → Nat → Nat
  | 0, _, _, _, _, _, pos => pos
  | fuel + 1, b, limit, hlim, mLt, mAmp, pos =>
    if h8 : pos + 8 ≤ limit then
      let w := readWord64Fast b pos (Nat.le_trans h8 hlim)
      if hasByteMask w mLt || hasByteMask w mAmp then
        pos
      else
        scanTextWordLoop fuel b limit hlim mLt mAmp (pos + 8)
    else
      pos

private def scanTextTailLoop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → Nat → Nat
  | 0, _, limit, _, _ => limit
  | fuel + 1, b, limit, hlim, pos =>
    if h : pos < limit then
      let c := b[pos]'(Nat.lt_of_lt_of_le h hlim)
      if c == 0x3C || c == 0x26 then
        pos
      else
        scanTextTailLoop fuel b limit hlim (pos + 1)
    else
      limit

/-- Fast XML text-run scanner skipping 8 bytes per iteration while free of `'<'` and `'&'`. -/
@[inline] def scanTextSwar (b : ByteArray) (start stop : Nat) : Nat :=
  let mLt := broadcastByte 0x3C
  let mAmp := broadcastByte 0x26
  if hlim : stop ≤ b.size then
    if start ≥ stop then stop
    else
      let p := scanTextWordLoop ((stop - start) / 8) b stop hlim mLt mAmp start
      scanTextTailLoop (stop - p) b stop hlim p
  else
    let limit := b.size
    if start ≥ limit then limit
    else
      let p := scanTextWordLoop ((limit - start) / 8) b limit (Nat.le_refl _) mLt mAmp start
      scanTextTailLoop (limit - p) b limit (Nat.le_refl _) p

/-! ## XML Attribute-Value SWAR Scanner (`quote`, `'&'`, and `'<'`) -/

private def scanAttrWordLoop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → UInt64 → UInt64 → UInt64 → Nat → Nat
  | 0, _, _, _, _, _, _, pos => pos
  | fuel + 1, b, limit, hlim, mQuote, mAmp, mLt, pos =>
    if h8 : pos + 8 ≤ limit then
      let w := readWord64Fast b pos (Nat.le_trans h8 hlim)
      if hasByteMask w mQuote || hasByteMask w mAmp || hasByteMask w mLt then
        pos
      else
        scanAttrWordLoop fuel b limit hlim mQuote mAmp mLt (pos + 8)
    else
      pos

private def scanAttrTailLoop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → UInt8 → Nat → Nat
  | 0, _, limit, _, _, _ => limit
  | fuel + 1, b, limit, hlim, quote, pos =>
    if h : pos < limit then
      let c := b[pos]'(Nat.lt_of_lt_of_le h hlim)
      if c == quote || c == 0x26 || c == 0x3C then
        pos
      else
        scanAttrTailLoop fuel b limit hlim quote (pos + 1)
    else
      limit

/-- Fast XML attribute-value scanner skipping 8 bytes per iteration while free of `quote`, `'&'`, and `'<'`. -/
@[inline] def scanAttrSwar (b : ByteArray) (start stop : Nat) (quote : UInt8) : Nat :=
  let mQuote := broadcastByte quote
  let mAmp := broadcastByte 0x26
  let mLt := broadcastByte 0x3C
  if hlim : stop ≤ b.size then
    if start ≥ stop then stop
    else
      let p := scanAttrWordLoop ((stop - start) / 8) b stop hlim mQuote mAmp mLt start
      scanAttrTailLoop (stop - p) b stop hlim quote p
  else
    let limit := b.size
    if start ≥ limit then limit
    else
      let p := scanAttrWordLoop ((limit - start) / 8) b limit (Nat.le_refl _) mQuote mAmp mLt start
      scanAttrTailLoop (limit - p) b limit (Nat.le_refl _) quote p

/-! ## XML Serializer Escape Scanners -/

private def scanSerTextWordLoop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → UInt64 → UInt64 → UInt64 → UInt64 → Nat → Nat
  | 0, _, _, _, _, _, _, _, pos => pos
  | fuel + 1, b, limit, hlim, mLt, mGt, mAmp, mCr, pos =>
    if h8 : pos + 8 ≤ limit then
      let w := readWord64Fast b pos (Nat.le_trans h8 hlim)
      if hasByteMask w mLt || hasByteMask w mGt || hasByteMask w mAmp || hasByteMask w mCr then
        pos
      else
        scanSerTextWordLoop fuel b limit hlim mLt mGt mAmp mCr (pos + 8)
    else
      pos

private def scanSerTextTailLoop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → Nat → Nat
  | 0, _, limit, _, _ => limit
  | fuel + 1, b, limit, hlim, pos =>
    if h : pos < limit then
      let c := b[pos]'(Nat.lt_of_lt_of_le h hlim)
      if c == 0x3C || c == 0x3E || c == 0x26 || c == 0x0D then
        pos
      else
        scanSerTextTailLoop fuel b limit hlim (pos + 1)
    else
      limit

/-- Scan `b[start..stop]` 8 bytes at a time for characters requiring XML text escaping (`<`, `>`, `&`, `\r`). -/
@[inline] def scanSerializeTextSwar (b : ByteArray) (start stop : Nat) : Nat :=
  let mLt := broadcastByte 0x3C
  let mGt := broadcastByte 0x3E
  let mAmp := broadcastByte 0x26
  let mCr := broadcastByte 0x0D
  if hlim : stop ≤ b.size then
    if start ≥ stop then stop
    else
      let p := scanSerTextWordLoop ((stop - start) / 8) b stop hlim mLt mGt mAmp mCr start
      scanSerTextTailLoop (stop - p) b stop hlim p
  else
    let limit := b.size
    if start ≥ limit then limit
    else
      let p := scanSerTextWordLoop ((limit - start) / 8) b limit (Nat.le_refl _) mLt mGt mAmp mCr start
      scanSerTextTailLoop (limit - p) b limit (Nat.le_refl _) p

private def scanSerAttrWordLoop :
    Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → UInt64 → UInt64 → UInt64 → UInt64 → UInt64 → Nat → Nat
  | 0, _, _, _, _, _, _, _, _, pos => pos
  | fuel + 1, b, limit, hlim, mQuot, mLt, mGt, mAmp, mSp, pos =>
    if h8 : pos + 8 ≤ limit then
      let w := readWord64Fast b pos (Nat.le_trans h8 hlim)
      if hasByteMask w mQuot || hasByteMask w mLt || hasByteMask w mGt ||
         hasByteMask w mAmp || hasByteLtMask w mSp then
        pos
      else
        scanSerAttrWordLoop fuel b limit hlim mQuot mLt mGt mAmp mSp (pos + 8)
    else
      pos

private def scanSerAttrTailLoop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → Nat → Nat
  | 0, _, limit, _, _ => limit
  | fuel + 1, b, limit, hlim, pos =>
    if h : pos < limit then
      let c := b[pos]'(Nat.lt_of_lt_of_le h hlim)
      if c == 0x22 || c == 0x3C || c == 0x3E || c == 0x26 || c < 0x20 then
        pos
      else
        scanSerAttrTailLoop fuel b limit hlim (pos + 1)
    else
      limit

/-- Scan `b[start..stop]` 8 bytes at a time for characters requiring XML attribute escaping (`"`, `<`, `>`, `&`, `< 0x20`). -/
@[inline] def scanSerializeAttrSwar (b : ByteArray) (start stop : Nat) : Nat :=
  let mQuot := broadcastByte 0x22
  let mLt := broadcastByte 0x3C
  let mGt := broadcastByte 0x3E
  let mAmp := broadcastByte 0x26
  let mSp := broadcastByte 0x20
  if hlim : stop ≤ b.size then
    if start ≥ stop then stop
    else
      let p := scanSerAttrWordLoop ((stop - start) / 8) b stop hlim mQuot mLt mGt mAmp mSp start
      scanSerAttrTailLoop (stop - p) b stop hlim p
  else
    let limit := b.size
    if start ≥ limit then limit
    else
      let p := scanSerAttrWordLoop ((limit - start) / 8) b limit (Nat.le_refl _) mQuot mLt mGt mAmp mSp start
      scanSerAttrTailLoop (limit - p) b limit (Nat.le_refl _) p

/-! ## SWAR-Accelerated RFC 3629 UTF-8 Validator -/

private def validateUtf8Step (b : ByteArray) (limit : Nat) (hlim : limit ≤ b.size)
    (pos : Nat) (h : pos < limit) : Option Nat :=
  let b0 := b[pos]'(Nat.lt_of_lt_of_le h hlim)
  if b0 == 0x00 then
    none
  else if b0 < 0x80 then
    some (pos + 1)
  else if 0xC2 ≤ b0 && b0 ≤ 0xDF then
    if h1 : pos + 1 < limit then
      let b1 := b[pos + 1]'(Nat.lt_of_lt_of_le h1 hlim)
      if (b1 &&& 0xC0) == 0x80 then some (pos + 2) else none
    else none
  else if 0xE0 ≤ b0 && b0 ≤ 0xEF then
    if h2 : pos + 2 < limit then
      let b1 := b[pos + 1]'(by omega)
      let b2 := b[pos + 2]'(Nat.lt_of_lt_of_le h2 hlim)
      let ok1 :=
        if b0 == 0xE0 then 0xA0 ≤ b1 && b1 ≤ 0xBF
        else if b0 == 0xED then 0x80 ≤ b1 && b1 ≤ 0x9F
        else 0x80 ≤ b1 && b1 ≤ 0xBF
      if ok1 && (b2 &&& 0xC0) == 0x80 then some (pos + 3) else none
    else none
  else if 0xF0 ≤ b0 && b0 ≤ 0xF4 then
    if h3 : pos + 3 < limit then
      let b1 := b[pos + 1]'(by omega)
      let b2 := b[pos + 2]'(by omega)
      let b3 := b[pos + 3]'(Nat.lt_of_lt_of_le h3 hlim)
      let ok1 :=
        if b0 == 0xF0 then 0x90 ≤ b1 && b1 ≤ 0xBF
        else if b0 == 0xF4 then 0x80 ≤ b1 && b1 ≤ 0x8F
        else 0x80 ≤ b1 && b1 ≤ 0xBF
      if ok1 && (b2 &&& 0xC0) == 0x80 && (b3 &&& 0xC0) == 0x80 then
        some (pos + 4)
      else none
    else none
  else
    none

private def validateUtf8Loop : Nat → (b : ByteArray) → (limit : Nat) → limit ≤ b.size → Nat → Option Nat
  | 0, _, limit, _, pos => if pos < limit then some pos else none
  | fuel + 1, b, limit, hlim, pos =>
    if h8 : pos + 8 ≤ limit then
      let w := readWord64Fast b pos (Nat.le_trans h8 hlim)
      if isAsciiWord w && !hasZeroByte w then
        validateUtf8Loop fuel b limit hlim (pos + 8)
      else
        match validateUtf8Step b limit hlim pos (by omega) with
        | some next => validateUtf8Loop fuel b limit hlim next
        | none => some pos
    else if h : pos < limit then
      match validateUtf8Step b limit hlim pos h with
      | some next => validateUtf8Loop fuel b limit hlim next
      | none => some pos
    else
      none

/--
Validate UTF-8 (and reject NUL `0x00` bytes) over `b[start..stop]`, skipping 8-byte ASCII runs via SWAR.
Returns `none` if valid, or `some badOffset` at the first invalid byte.
-/
def validateUtf8RangeSwar (b : ByteArray) (start stop : Nat) : Option Nat :=
  let limit := if stop ≤ b.size then stop else b.size
  if hlim : limit ≤ b.size then
    if start ≥ limit then none
    else validateUtf8Loop (limit - start) b limit hlim start
  else
    none

/-- Validate UTF-8 (and reject NUL `0x00`) across the entire `ByteArray`. -/
@[inline] def validateUtf8Swar (b : ByteArray) : Option Nat :=
  validateUtf8RangeSwar b 0 b.size

end LakeportXml.Swar
