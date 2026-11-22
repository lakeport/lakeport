import LakeportWeb.Wire.Raw

open Lakeport.Web.Wire.Raw

private def fixture : Bytes :=
  [76, 80, 82, 84, 2, 0, 0, 0, 5, 0, 0, 0, 1, 0, 0, 0,
   7, 0, 0, 0, 1, 0, 0, 0, 239, 205, 171, 137, 2, 0, 0, 0,
   5, 0, 0, 0, 65, 0, 239, 187, 191, 4, 0, 0, 0, 244, 143, 191, 191, 0, 0, 0, 0]

private def frame : Frame :=
  ⟨5, [⟨7, [2309737967],
    [String.ofList [Char.ofNat 65, Char.ofNat 0, Char.ofNat 65279],
     String.ofList [Char.ofNat 1114111]], none⟩]⟩

#guard (match encode frame with | .ok bs => bs == fixture | .error _ => false)
#guard (match encodeTail frame with | .ok bs => bs == fixture | .error _ => false)
#guard (match decode fixture with | .ok f => f == frame | .error _ => false)
#guard (match decodeTail fixture with | .ok f => f == frame | .error _ => false)
#guard (match decodeCount fixture with | .ok f => f == frame | .error _ => false)
#guard frameSize frame == 53
#guard (match decode [] with | .error e => e == .truncated | .ok _ => false)
#guard (match decode (fixture ++ [0]) with | .error e => e == .trailingBytes | .ok _ => false)
#guard (match decode (0 :: fixture.drop 1) with | .error e => e == .badMagic | .ok _ => false)
#guard (match decode (fixture.take 4 ++ [3] ++ fixture.drop 5) with | .error e => e == .badVersion | .ok _ => false)
#guard (match decode (fixture.take 12 ++ [2] ++ fixture.drop 13) with | .error e => e == .truncated | .ok _ => false)
#guard (match decode (fixture.take 12 ++ [0] ++ fixture.drop 13) with | .error e => e == .trailingBytes | .ok _ => false)
#guard (match decode (fixture.take 20 ++ [255,255,255,255] ++ fixture.drop 24) with
  | .error e => e == .impossibleCount | .ok _ => false)
#guard (match decode (fixture.take 36 ++ [255] ++ fixture.drop 37) with
  | .error e => e == .malformedUTF8 | .ok _ => false)
#guard (match decode (fixture.take 10) with | .error e => e == .truncated | .ok _ => false)
#guard (parseUTF8 [192, 128]).isNone
#guard (parseUTF8 [237, 160, 128]).isNone
#guard (parseUTF8 [244, 144, 128, 128]).isNone

-- The two headers are exact, so accepted bytes never carry a permissive suffix.
example (bs : Bytes) (f : Frame) (h : decode bs = .ok f) :
    encode f = .ok bs := decode_exact bs f h

