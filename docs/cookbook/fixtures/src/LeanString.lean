/-! Cookbook fixture for `docs/cookbook/lean-string.md` (verified on Lean 4.35.0). -/
namespace Cookbook.LeanString

-- Trimming whitespace (returns `String.Slice`; convert with `.toString` or `.copy`)
def cleanInput (raw : String) : String :=
  raw.trimAscii.toString

#guard cleanInput "  hello world \n\t " == "hello world"
#guard "  abc  ".trimAsciiStart.toString == "abc  "
#guard "  abc  ".trimAsciiEnd.toString == "  abc"

-- Splitting strings
#guard "a,b,c".splitOn "," == ["a", "b", "c"]
#guard "a,,b".splitOn "," == ["a", "", "b"]
#guard "one two\tthree".splitToList Char.isWhitespace == ["one", "two", "three"]

-- Joining strings
#guard ", ".intercalate ["alpha", "beta", "gamma"] == "alpha, beta, gamma"
#guard String.join ["foo", "-", "bar"] == "foo-bar"

-- Prefix, suffix, containment, and replacement
#guard "https://example.com".startsWith "https://" == true
#guard "report.json".endsWith ".json" == true
#guard "hello world".contains "world" == true
#guard "hello world".contains 'w' == true
#guard "a_b_c".replace "_" "-" == "a-b-c"

-- Slicing from front and end (all return `String.Slice`; use `.toString`)
#guard ("abcdef".take 3).toString == "abc"
#guard ("abcdef".drop 2).toString == "cdef"
#guard ("abcdef".takeEnd 2).toString == "ef"
#guard ("abcdef".dropEnd 2).toString == "abcd"

-- Safe prefix/suffix stripping (`Option String.Slice`)
def stripQuery (url : String) : String :=
  match url.splitOn "?" with
  | path :: _ => path
  | [] => url

#guard ("/items/42".dropPrefix? "/items/").map (·.toString) == some "42"
#guard ("file.lp".dropSuffix? ".lp").map (·.toString) == some "file"
#guard "/items/42".stripPrefix "/items/" == "42"
#guard stripQuery "/items?page=2" == "/items"

-- Parsing numbers (`Nat` and `Int`)
#guard "42".toNat? == some 42
#guard "-7".toNat? == none
#guard " 42 ".trimAscii.toNat? == some 42
#guard "-7".toInt? == some (-7)
#guard "abc".toInt? == none
#guard Nat.repr 42 == "42"
#guard Int.repr (-7) == "-7"

-- Case conversion and character predicates
#guard "LakePort".toLower == "lakeport"
#guard "LakePort".toUpper == "LAKEPORT"
#guard '7'.isDigit == true
#guard 'a'.isAlpha == true
#guard 'A'.toLower == 'a'
#guard 'z'.toUpper == 'Z'
#guard "abc".toList == ['a', 'b', 'c']
#guard String.ofList ['a', 'b', 'c'] == "abc"
#guard "hello".length == 5
#guard "hello".utf8ByteSize == 5
#guard "€".length == 1
#guard "€".utf8ByteSize == 3

-- Parsing a `k=v` query parameter without deprecated APIs
def parseQueryParam (query key : String) : Option String :=
  let prefix_ := key ++ "="
  let pairs := query.splitOn "&"
  pairs.findSome? fun pair =>
    (pair.dropPrefix? prefix_).map (·.toString)

#guard parseQueryParam "page=3&sort=asc" "page" == some "3"
#guard parseQueryParam "page=3&sort=asc" "missing" == none

end Cookbook.LeanString
