# Lean 4.35 `String`, `String.Slice`, `Char`, and number parsing (`lean-string`)

Cheat sheet of the `String`, `String.Slice`, `Char`, `Nat`, and `Int` APIs that actually exist in Lakeport's pinned Lean 4.35.0 toolchain, plus the older Lean 4 names that were removed or changed return types.

## API (Lean 4.35.0 verified)

| Task | Lean 4.35 API | Return type | Notes |
| --- | --- | --- | --- |
| Trim whitespace | `s.trimAscii.toString` | `String` (`trimAscii` returns `String.Slice`) | `String.trim` does **not** exist in 4.35 |
| Trim start / end | `s.trimAsciiStart.toString`, `s.trimAsciiEnd.toString` | `String` | `trimLeft` / `trimRight` do **not** exist |
| Split on substring | `s.splitOn sep` | `List String` | Default `sep := " "` |
| Split on char predicate | `s.splitToList (· == ',')` | `List String` | `s.split pat` returns `Std.Iter String.Slice`, not `List` |
| Join with separator | `sep.intercalate xs` | `String` | Also `String.join xs` (no separator) |
| Prefix / suffix test | `s.startsWith pat`, `s.endsWith pat` | `Bool` | `pat` accepts `String`, `Char`, or `Char → Bool` |
| Substring / char test | `s.contains pat` | `Bool` | Accepts `String` or `Char` |
| Replace all | `s.replace pat rep` | `String` | Generic pattern + replacement |
| Front / end slice | `(s.take n).toString`, `(s.drop n).toString`, `(s.takeEnd n).toString`, `(s.dropEnd n).toString` | `String` (each slice op returns `String.Slice`) | `dropRight` / `takeRight` do **not** exist |
| Strip prefix / suffix | `(s.dropPrefix? p).map (·.toString)`, `(s.dropSuffix? p).map (·.toString)`, `s.stripPrefix p` | `Option String` / `String` | `String.stripSuffix` does **not** exist |
| Parse `Nat` / `Int` | `s.toNat?`, `s.toInt?`, `slice.toNat?`, `slice.toInt?` | `Option Nat` / `Option Int` | Works directly on `String.Slice` too |
| Format `Nat` / `Int` | `Nat.repr n`, `Int.repr i`, `toString x` | `String` | |
| Case conversion | `s.toLower`, `s.toUpper`, `c.toLower`, `c.toUpper` | `String` / `Char` | |
| Char list round-trip | `s.toList`, `String.ofList cs` | `List Char` / `String` | Prefer over `String.data` / `String.mk` |
| Length vs UTF-8 bytes | `s.length`, `s.utf8ByteSize` | `Nat` | `length` = Unicode scalars; `utf8ByteSize` = bytes |
| Char predicates | `c.isDigit`, `c.isAlpha`, `c.isAlphanum`, `c.isWhitespace` | `Bool` | Also `c.toNat`, `Char.ofNat` |

## Minimal example

Checked by: `docs/cookbook/fixtures/src/LeanString.lean`

```lean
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
```

## Removed and deprecated names in Lean 4.35.0

Verified directly against `/home/ubuntu/shm-offload-20261110/lakeport-contract-toolchain-ubuntu/lean-4.35.0-linux/bin/lean`:

- **Removed (`Unknown constant`)**: `String.trim`, `String.trimLeft`, `String.trimRight`, `String.dropRight`, `String.takeRight`, `String.stripSuffix`, `String.posOf`, `String.Slice.splitOn`.
- **Changed return type**: `String.trimAscii`, `String.take`, `String.drop`, `String.takeEnd`, `String.dropEnd`, `String.takeWhile`, `String.dropWhile`, `String.dropPrefix?`, `String.dropSuffix?` return `String.Slice` (or `Option String.Slice`). Chain slice operations or call `.toString` / `.copy` to obtain a `String`.
- **Changed `String.split`**: returns `Std.Iter String.Slice`. Use `String.splitOn` (delimiter string) or `String.splitToList` (`Char → Bool`) when you want `List String`.
- **Legacy names**: `String.toSubstring` returns `Substring.Raw`; prefer `String.toSlice : String → String.Slice`. Prefer `String.ofList` / `String.toList` over `String.mk` / `String.data`.

## See also

- `lakeport docs json-codec` (`LakeportJson`)
- `lakeport docs routing-startup` (`LakeportRouter.parsePathSegments`, `decodeNatSeg`)
- `lakeport docs tactic-recipes`
