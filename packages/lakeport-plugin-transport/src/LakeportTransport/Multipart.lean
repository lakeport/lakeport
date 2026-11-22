import LakeportTransport.Binary
namespace LakeportTransport

structure FormPart where
  name : String
  filename : Option String := none
  contentType : String := "application/octet-stream"
  bytes : ByteArray
  deriving Inhabited

private def quoted (s : String) : String :=
  (((s.replace "\\" "%5C").replace "\r" "%0D").replace "\n" "%0A").replace "\"" "%22"

private def partHeader (boundary : String) (p : FormPart) : String :=
  "--" ++ boundary ++ "\r\nContent-Disposition: form-data; name=\"" ++ quoted p.name ++ "\"" ++
    (match p.filename with | none => "" | some f => "; filename=\"" ++ quoted f ++ "\"") ++
    "\r\nContent-Type: " ++ p.contentType ++ "\r\n\r\n"

/-- Caller supplies a unique boundary; reject even a possible collision rather than
silently corrupting binary data. Duplicate field names and order are preserved.
This is bounded in-memory FormData; file-backed streaming is a separate contract. -/
def multipartBody (boundary : String) (parts : List FormPart) : Option (String × String) := do
  if boundary.length < 16 || boundary.length > 70 ||
      !boundary.toList.all (fun c => c.isAlphanum && c.toNat < 128 || c == '-' || c == '_') ||
      parts.length > 128 then none else do
  let mut bytes := ByteArray.empty
  for p in parts do
    if p.name.utf8ByteSize > 1024 || (p.filename.getD "").utf8ByteSize > 1024 ||
        p.contentType.utf8ByteSize > 256 || p.contentType.isEmpty ||
        !p.contentType.toList.all (fun c => 32 ≤ c.toNat && c.toNat < 127) ||
        p.bytes.size > 8388608 || boundary.toUTF8.data.toList.isInfixOf_internal p.bytes.data.toList then
      none
    else
      let header := (partHeader boundary p).toUTF8
      if bytes.size + header.size + p.bytes.size + 2 > 8388608 then none else
        bytes := bytes ++ header ++ p.bytes ++ "\r\n".toUTF8
  let ending := ("--" ++ boundary ++ "--\r\n").toUTF8
  if bytes.size + ending.size > 8388608 then none else
    some ("multipart/form-data; boundary=" ++ boundary, encodeBase64 (bytes ++ ending))

example : encodeBase64 "f".toUTF8 = "Zg==" := by decide
example : encodeBase64 "fo".toUTF8 = "Zm8=" := by decide
example : encodeBase64 "foo".toUTF8 = "Zm9v" := by decide
example : multipartBody "bad" [] = none := by decide
end LakeportTransport
