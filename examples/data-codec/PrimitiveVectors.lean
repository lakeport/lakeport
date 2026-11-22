import LakeportDataCodec.Signatures
open Lakeport.DataCodec
def same [BEq α] [BEq ε] : Except ε α → Except ε α → Bool
  | .ok a, .ok b => a == b
  | .error a, .error b => a == b
  | _, _ => false
-- u32-0
#eval (same (encodeU32 0) (.ok ([0,0,0,0] : Bytes)))
-- u32-prefix-0
#eval (same (parseU32 (([0,0,0,0] : Bytes) ++ [165,255])) (.ok (0, [165,255])))
-- u32-1
#eval (same (encodeU32 1) (.ok ([1,0,0,0] : Bytes)))
-- u32-prefix-1
#eval (same (parseU32 (([1,0,0,0] : Bytes) ++ [165,255])) (.ok (1, [165,255])))
-- u32-255
#eval (same (encodeU32 255) (.ok ([255,0,0,0] : Bytes)))
-- u32-prefix-255
#eval (same (parseU32 (([255,0,0,0] : Bytes) ++ [165,255])) (.ok (255, [165,255])))
-- u32-256
#eval (same (encodeU32 256) (.ok ([0,1,0,0] : Bytes)))
-- u32-prefix-256
#eval (same (parseU32 (([0,1,0,0] : Bytes) ++ [165,255])) (.ok (256, [165,255])))
-- u32-305419896
#eval (same (encodeU32 305419896) (.ok ([120,86,52,18] : Bytes)))
-- u32-prefix-305419896
#eval (same (parseU32 (([120,86,52,18] : Bytes) ++ [165,255])) (.ok (305419896, [165,255])))
-- u32-4294967295
#eval (same (encodeU32 4294967295) (.ok ([255,255,255,255] : Bytes)))
-- u32-prefix-4294967295
#eval (same (parseU32 (([255,255,255,255] : Bytes) ++ [165,255])) (.ok (4294967295, [165,255])))
-- u32-range-4294967296
#eval (same (encodeU32 4294967296) (.error .tooLarge))
-- u32-range-4294967297
#eval (same (encodeU32 4294967297) (.error .tooLarge))
-- truncated-0
#eval (same (parseU32 ([] : Bytes)) (.error .truncated))
-- truncated-1
#eval (same (parseU32 ([120] : Bytes)) (.error .truncated))
-- truncated-2
#eval (same (parseU32 ([120,86] : Bytes)) (.error .truncated))
-- truncated-3
#eval (same (parseU32 ([120,86,52] : Bytes)) (.error .truncated))
-- magnitude-0
#eval (magnitude 0 == ([] : Bytes))
-- magnitude-parse-0
#eval (same (parseMagnitude ([] : Bytes)) (.ok 0))
-- magnitude-1
#eval (magnitude 1 == ([1] : Bytes))
-- magnitude-parse-1
#eval (same (parseMagnitude ([1] : Bytes)) (.ok 1))
-- magnitude-255
#eval (magnitude 255 == ([255] : Bytes))
-- magnitude-parse-255
#eval (same (parseMagnitude ([255] : Bytes)) (.ok 255))
-- magnitude-256
#eval (magnitude 256 == ([0,1] : Bytes))
-- magnitude-parse-256
#eval (same (parseMagnitude ([0,1] : Bytes)) (.ok 256))
-- magnitude-65536
#eval (magnitude 65536 == ([0,0,1] : Bytes))
-- magnitude-parse-65536
#eval (same (parseMagnitude ([0,0,1] : Bytes)) (.ok 65536))
-- magnitude-1208925819614629174706467
#eval (magnitude 1208925819614629174706467 == ([35,1,0,0,0,0,0,0,0,0,1] : Bytes))
-- magnitude-parse-1208925819614629174706467
#eval (same (parseMagnitude ([35,1,0,0,0,0,0,0,0,0,1] : Bytes)) (.ok 1208925819614629174706467))
-- noncanonical-00
#eval (same (parseMagnitude ([0] : Bytes)) (.error .nonCanonicalNat))
-- noncanonical-0100
#eval (same (parseMagnitude ([1,0] : Bytes)) (.error .nonCanonicalNat))
-- noncanonical-0000
#eval (same (parseMagnitude ([0,0] : Bytes)) (.error .nonCanonicalNat))
-- noncanonical-230100
#eval (same (parseMagnitude ([35,1,0] : Bytes)) (.error .nonCanonicalNat))
-- utf8-encode-0
#eval (utf8Bytes (String.ofList []) == ([] : Bytes))
-- utf8-parse-0
#eval (same (parseUTF8 ([] : Bytes)) (.ok (String.ofList [])))
-- utf8-encode-1
#eval (utf8Bytes (String.ofList [Char.ofNat 113]) == ([113] : Bytes))
-- utf8-parse-1
#eval (same (parseUTF8 ([113] : Bytes)) (.ok (String.ofList [Char.ofNat 113])))
-- utf8-encode-2
#eval (utf8Bytes (String.ofList [Char.ofNat 0]) == ([0] : Bytes))
-- utf8-parse-2
#eval (same (parseUTF8 ([0] : Bytes)) (.ok (String.ofList [Char.ofNat 0])))
-- utf8-encode-3
#eval (utf8Bytes (String.ofList [Char.ofNat 65279]) == ([239,187,191] : Bytes))
-- utf8-parse-3
#eval (same (parseUTF8 ([239,187,191] : Bytes)) (.ok (String.ofList [Char.ofNat 65279])))
-- utf8-encode-4
#eval (utf8Bytes (String.ofList [Char.ofNat 955,Char.ofNat 128578]) == ([206,187,240,159,153,130] : Bytes))
-- utf8-parse-4
#eval (same (parseUTF8 ([206,187,240,159,153,130] : Bytes)) (.ok (String.ofList [Char.ofNat 955,Char.ofNat 128578])))
-- utf8-encode-5
#eval (utf8Bytes (String.ofList [Char.ofNat 0,Char.ofNat 65279,Char.ofNat 113]) == ([0,239,187,191,113] : Bytes))
-- utf8-parse-5
#eval (same (parseUTF8 ([0,239,187,191,113] : Bytes)) (.ok (String.ofList [Char.ofNat 0,Char.ofNat 65279,Char.ofNat 113])))
-- invalid-utf8-80
#eval (same (parseUTF8 ([128] : Bytes)) (.error .malformedUTF8))
-- invalid-utf8-c080
#eval (same (parseUTF8 ([192,128] : Bytes)) (.error .malformedUTF8))
-- invalid-utf8-c1bf
#eval (same (parseUTF8 ([193,191] : Bytes)) (.error .malformedUTF8))
-- invalid-utf8-e282
#eval (same (parseUTF8 ([226,130] : Bytes)) (.error .malformedUTF8))
-- invalid-utf8-eda080
#eval (same (parseUTF8 ([237,160,128] : Bytes)) (.error .malformedUTF8))
-- invalid-utf8-f4908080
#eval (same (parseUTF8 ([244,144,128,128] : Bytes)) (.error .malformedUTF8))
-- invalid-utf8-ff
#eval (same (parseUTF8 ([255] : Bytes)) (.error .malformedUTF8))
-- width-0-0
#eval ((encodeMagnitude 0 0).isOk == true)
-- width-0-1
#eval ((encodeMagnitude 0 1).isOk == false)
-- width-1-255
#eval ((encodeMagnitude 1 255).isOk == true)
-- width-1-256
#eval ((encodeMagnitude 1 256).isOk == false)
-- width-10-1208925819614629174706467
#eval ((encodeMagnitude 10 1208925819614629174706467).isOk == false)
-- width-11-1208925819614629174706467
#eval ((encodeMagnitude 11 1208925819614629174706467).isOk == true)
-- cursor-count
#eval (match readU32Cursor (cursor [120,86,52,18,165,255]) with | .ok (n,r) => n == 305419896 && r.bytes == [165,255] && r.remaining == 2 | _ => false)
