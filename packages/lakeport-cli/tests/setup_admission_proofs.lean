import LakeportCli.Setup

namespace LakeportCli.Setup.Proofs

open LakeportCli.Setup

/-! ## Minimal Contract Fixture & Embedded Contract Check -/

private def sampleShaA : String :=
  "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

private def sampleShaB : String :=
  "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

private def sampleShaC : String :=
  "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"

private def sampleShaD : String :=
  "dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"

private def zeroSha : String :=
  "0000000000000000000000000000000000000000000000000000000000000000"

private def testContract : RuntimeBundleContract := {
  contractSchema := "lakeport.runtime-bundle-contract/1"
  bundleSchema := "lakeport.runtime-bundle/2"
  supportedSchemas := #["lakeport.runtime-bundle/2"]
  legacySchemas := #["lakeport.runtime-bundle/1"]
  releaseRepository := "lakeport/lakeport"
  defaultReleaseBaseUrl := "https://github.com/lakeport/lakeport/releases"
  assetPrefix := "lakeport-runtime-"
  assetSuffix := ".tar.gz"
  checksumsFilename := "SHA256SUMS.txt"
  supportedTargets := #["linux-x64", "linux-arm64", "darwin-arm64", "darwin-x64", "win32-x64"]
  pinLean := "4.35.0"
  pinLeanToolchain := "leanprover/lean4:v4.35.0"
  pinEmsdk := "3.1.44"
  pinTailwind := "4.3.5"
  capabilities := #["managed-web-sdk-v2", "closure-receipt-relocation"]
  allowedTopLevelDirs := #["archives", "closure", "webrt", "em-cache", "sdk"]
  allowedTopLevelFiles := #["manifest.json"]
  requiredFiles := #[
    "manifest.json",
    "archives/libStd.a",
    "closure/archives/libComponentEntry2Closure.a",
    "webrt/build/leanrt/libleanrt.a",
    "webrt/build/init/libInit.a"
  ]
  requiredArchiveFiles := #[
    "archives/libStd.a",
    "closure/archives/libComponentEntry2Closure.a",
    "webrt/build/leanrt/libleanrt.a"
  ]
  requiredWebrtPins := #[
    ("webrt/build/init/libInit.a", sampleShaD)
  ]
  requiredClosureRoots := #["LakeportWeb.Entry2.Root", "LakeportStyle"]
  requiredSdkPackages := #["lakeport-style"]
  requiredNonEmptyPrefixes := #["closure/lib/"]
}

/-! ## 1. Embedded Contract Presence Proof -/

set_option maxRecDepth 65536 in
theorem embedded_contract_is_json_object :
    pureStartsWith embeddedRuntimeBundleContractJson "{" = true := by
  rfl

/-! ## 2. Version Validation & Tag-Injection Rejection Proofs -/

theorem zero_sha_rejected : isValidHex64 zeroSha = false := by
  rfl

theorem valid_versions_accepted :
    (validateVersionToken "latest").isOk = true ∧
    (validateVersionToken "0.0.0-starter.1").isOk = true ∧
    (validateVersionToken "v0.0.0-starter.1").isOk = true := by
  exact ⟨rfl, rfl, rfl⟩

theorem tag_injection_versions_rejected :
    (validateVersionToken "").isOk = false ∧
    (validateVersionToken "../evil").isOk = false ∧
    (validateVersionToken "v1/evil").isOk = false ∧
    (validateVersionToken "v1?x=1").isOk = false ∧
    (validateVersionToken "v1#frag").isOk = false ∧
    (validateVersionToken "v1%2fevil").isOk = false ∧
    (validateVersionToken "v1..2").isOk = false ∧
    (validateVersionToken "-bad").isOk = false := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

/-- Universal theorem: any non-alphanumeric leading char is rejected as a version token. -/
theorem version_non_alnum_leading_rejected (c : Char) (rest : List Char)
    (h : isAsciiAlphaNum c = false) :
    (validateVersionToken (String.ofList (c :: rest))).isOk = false := by
  unfold validateVersionToken
  by_cases hlen : 128 < rest.length + 1
  · simp [hlen, Except.isOk, Except.toBool]
  · simp [hlen, h, Except.isOk, Except.toBool]

/-! ## 3. Release URL Normalization & Routing Proofs -/

theorem default_release_route_is_canonical_latest_download :
    (match planRuntimeRelease testContract none none "linux-x64" with
     | .ok plan =>
       plan.baseSpec.kind == .githubReleases &&
       plan.baseSpec.normalizedBase == "https://github.com/lakeport/lakeport/releases" &&
       plan.baseSpec.normalizedFromLegacy == false &&
       plan.checksumsUrls == #["https://github.com/lakeport/lakeport/releases/latest/download/SHA256SUMS.txt"] &&
       plan.assetHint == "lakeport-runtime-<version>-linux-x64.tar.gz"
     | .error _ => false) = true := by
  rfl

theorem legacy_releases_download_override_normalizes :
    (match planRuntimeRelease testContract
        (some "https://github.com/lakeport/lakeport/releases/download/") none "linux-x64" with
     | .ok plan =>
       plan.baseSpec.kind == .githubReleases &&
       plan.baseSpec.normalizedFromLegacy == true &&
       plan.baseSpec.normalizedBase == "https://github.com/lakeport/lakeport/releases" &&
       plan.checksumsUrls == #["https://github.com/lakeport/lakeport/releases/latest/download/SHA256SUMS.txt"]
     | .error _ => false) = true := by
  rfl

theorem explicit_raw_and_v_versions_route_identically :
    (match planRuntimeRelease testContract none (some "0.0.0-starter.1") "linux-x64",
           planRuntimeRelease testContract none (some "v0.0.0-starter.1") "linux-x64" with
     | .ok p1, .ok p2 =>
       p1.checksumsUrls == #["https://github.com/lakeport/lakeport/releases/download/v0.0.0-starter.1/SHA256SUMS.txt"] &&
       p2.checksumsUrls == p1.checksumsUrls &&
       p1.assetHint == "lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz" &&
       p2.assetHint == p1.assetHint
     | _, _ => false) = true := by
  rfl

theorem file_base_url_supports_flat_layout :
    (match planRuntimeRelease testContract (some "file:///tmp/release-out") none "linux-x64" with
     | .ok plan =>
       plan.baseSpec.kind == .localDir &&
       plan.checksumsUrls[0]! == "file:///tmp/release-out/SHA256SUMS.txt"
     | .error _ => false) = true := by
  rfl

theorem unsafe_release_base_urls_rejected :
    (normalizeReleaseBaseUrl "").isOk = false ∧
    (normalizeReleaseBaseUrl "http://").isOk = false ∧
    (normalizeReleaseBaseUrl "https://").isOk = false ∧
    (normalizeReleaseBaseUrl "http:///").isOk = false ∧
    (normalizeReleaseBaseUrl "https://example.com/../evil/releases").isOk = false ∧
    (normalizeReleaseBaseUrl "ftp://example.com/releases").isOk = false ∧
    (normalizeReleaseBaseUrl "https://example.com/releases?foo=bar").isOk = false ∧
    (normalizeReleaseBaseUrl "https://example.com/releases#frag").isOk = false ∧
    (normalizeReleaseBaseUrl "file://").isOk = false := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

/-! ## 4. Strict `SHA256SUMS.txt` Resolution Proofs -/

private def validSumsText : String :=
  s!"{sampleShaA}  lakeport-0.0.0-starter.1-linux-x64.tar.gz\n" ++
  s!"{sampleShaB}  lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz\n"

set_option maxRecDepth 2048 in
theorem latest_resolves_unique_versioned_runtime_asset :
    (match resolveRuntimeChecksumEntry testContract validSumsText "linux-x64" "latest" with
     | .ok r =>
       r.assetName == "lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz" &&
       r.resolvedVersion == "0.0.0-starter.1" &&
       r.sha256 == sampleShaB
     | .error _ => false) = true := by
  rfl

set_option maxRecDepth 2048 in
theorem explicit_raw_and_v_resolve_from_checksums :
    (resolveRuntimeChecksumEntry testContract validSumsText "linux-x64" "0.0.0-starter.1").isOk = true ∧
    (resolveRuntimeChecksumEntry testContract validSumsText "linux-x64" "v0.0.0-starter.1").isOk = true := by
  exact ⟨rfl, rfl⟩

set_option maxRecDepth 2048 in
theorem unversioned_runtime_asset_never_admitted :
    let unversionedSums := s!"{sampleShaB}  lakeport-runtime-linux-x64.tar.gz\n"
    (resolveRuntimeChecksumEntry testContract unversionedSums "linux-x64" "latest").isOk = false := by
  rfl

set_option maxRecDepth 2048 in
theorem ambiguous_latest_checksums_rejected :
    let ambigSums :=
      s!"{sampleShaA}  lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz\n" ++
      s!"{sampleShaB}  lakeport-runtime-0.0.0-starter.2-linux-x64.tar.gz\n"
    (resolveRuntimeChecksumEntry testContract ambigSums "linux-x64" "latest").isOk = false := by
  rfl

set_option maxRecDepth 2048 in
theorem malformed_duplicate_and_zero_checksums_rejected :
    let dupSums :=
      s!"{sampleShaA}  lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz\n" ++
      s!"{sampleShaB}  lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz\n"
    let zeroSums := s!"{zeroSha}  lakeport-runtime-0.0.0-starter.1-linux-x64.tar.gz\n"
    let badLine := "not-a-valid-checksum-line\n"
    (resolveRuntimeChecksumEntry testContract dupSums "linux-x64" "latest").isOk = false ∧
    (resolveRuntimeChecksumEntry testContract zeroSums "linux-x64" "latest").isOk = false ∧
    (resolveRuntimeChecksumEntry testContract badLine "linux-x64" "latest").isOk = false := by
  exact ⟨rfl, rfl, rfl⟩

/-! ## 5. Tar Entry & Listing Security Proofs (Universal + Concrete) -/

private theorem toByteArray_toList_ofList (cs : List Char) :
    (String.ofList cs).toByteArray.data.toList = List.flatMap String.utf8EncodeChar cs := by
  simp [String.ofList, List.utf8Encode]

private theorem char_toNat_ne_of_ne {c d : Char} (h : c ≠ d) : c.val.toNat ≠ d.val.toNat := by
  intro heq
  apply h
  cases c with | mk cv cp =>
  cases d with | mk dv dp =>
  have hv : cv = dv := UInt32.eq_of_toBitVec_eq (BitVec.eq_of_toNat_eq heq)
  subst hv
  rfl

private theorem uint8_ofNat_toNat_lt {n : Nat} (h : n < 256) : (UInt8.ofNat n).toNat = n := by
  change n % 256 = n
  omega

private theorem utf8EncodeChar_cons_head (c : Char)
    (hNotReg : c ≠ '-') (hNotDir : c ≠ 'd') (hNotCr : c ≠ '\r') :
    ∃ b0 bs0, String.utf8EncodeChar c = b0 :: bs0 ∧ b0 ≠ 45 ∧ b0 ≠ 100 ∧ b0 ≠ 13 := by
  unfold String.utf8EncodeChar
  dsimp only
  have h1 : c.val.toNat ≠ 45 := char_toNat_ne_of_ne hNotReg
  have h2 : c.val.toNat ≠ 100 := char_toNat_ne_of_ne hNotDir
  have h3 : c.val.toNat ≠ 13 := char_toNat_ne_of_ne hNotCr
  have hb45 : (45 : UInt8).toNat = 45 := rfl
  have hb100 : (100 : UInt8).toNat = 100 := rfl
  have hb13 : (13 : UInt8).toNat = 13 := rfl
  split
  · refine ⟨UInt8.ofNat c.val.toNat, [], rfl, ?_, ?_, ?_⟩ <;>
    · intro heq
      have lhs := uint8_ofNat_toNat_lt (n := c.val.toNat) (by omega)
      have rhs := congrArg UInt8.toNat heq
      omega
  · split
    · refine ⟨_, _, rfl, ?_, ?_, ?_⟩ <;>
      · intro heq
        have lhs := uint8_ofNat_toNat_lt (n := c.val.toNat / 64 % 32 + 192) (by omega)
        have rhs := congrArg UInt8.toNat heq
        omega
    · split
      · refine ⟨_, _, rfl, ?_, ?_, ?_⟩ <;>
        · intro heq
          have lhs := uint8_ofNat_toNat_lt (n := c.val.toNat / 4096 % 16 + 224) (by omega)
          have rhs := congrArg UInt8.toNat heq
          omega
      · refine ⟨_, _, rfl, ?_, ?_, ?_⟩ <;>
        · intro heq
          have lhs := uint8_ofNat_toNat_lt (n := c.val.toNat / 262144 % 8 + 240) (by omega)
          have rhs := congrArg UInt8.toNat heq
          omega

/-- Universal theorem: ANY tar entry whose verbose type byte is not `'-'` or `'d'`
    (including symlinks `'l'`, hardlinks `'h'`, FIFOs `'p'`, devices `'b'`/`'c'`, sockets `'s'`)
    is rejected regardless of contract or entry path. -/
theorem tar_non_regular_non_dir_always_rejected
    (c : RuntimeBundleContract) (name : String) (ftype : Char) (rest : List Char)
    (hNotReg : ftype ≠ '-') (hNotDir : ftype ≠ 'd') (hNotCr : ftype ≠ '\r') :
    (validateTarEntryPair c name (String.ofList (ftype :: rest))).isOk = false := by
  unfold validateTarEntryPair dropRightByte
  obtain ⟨b0, bs0, henc, hbReg, hbDir, hbCr⟩ :=
    utf8EncodeChar_cons_head ftype hNotReg hNotDir hNotCr
  have htail_head : ∀ (ys : List UInt8),
      match ((ys ++ [b0]).dropWhile (· == 13)).reverse with
      | [] => False
      | x :: _ => x = b0 := by
    intro ys
    induction ys with
    | nil =>
      have hneBool : (b0 == 13) = false := beq_false_of_ne hbCr
      simp [hneBool]
    | cons y ys ih =>
      by_cases hy : (y == 13) = true
      · simp [hy]; exact ih
      · simp [hy]
  rw [toByteArray_toList_ofList, List.flatMap_cons, henc, List.cons_append]
  let tail := bs0 ++ List.flatMap String.utf8EncodeChar rest
  have hrev0 : (b0 :: tail).reverse = tail.reverse ++ [b0] := by simp
  have h1 := htail_head tail.reverse
  rw [← hrev0] at h1
  generalize hxs : ((b0 :: tail).reverse.dropWhile (· == 13)).reverse = xs at h1 ⊢
  cases xs with
  | nil => cases h1
  | cons ch cs =>
    subst h1
    by_cases hlt : cs.length < 9
    · simp [hlt, Except.isOk, Except.toBool]
    · have hcond : (ch != 45 && ch != 100) = true := by
        have h1' : (ch != 45) = true := bne_iff_ne.mpr hbReg
        have h2' : (ch != 100) = true := bne_iff_ne.mpr hbDir
        simp [h1', h2']
      simp [hlt, hcond, Except.isOk, Except.toBool]

set_option maxRecDepth 2048 in
theorem tar_unsafe_entries_rejected :
    let okNames := "./\n./manifest.json\n"
    let okVerb := "drwxr-xr-x 0/0 0 2026-01-01 00:00 ./\n-rw-r--r-- 0/0 10 2026-01-01 00:00 ./manifest.json\n"
    (validateTarListingPure testContract okNames okVerb).isOk = true ∧
    (validateTarListingPure testContract "manifest.json\narchives/evil" "-rw-r--r-- 0/0 10 2026-01-01 00:00 manifest.json\nlrwxrwxrwx 0/0 0 2026-01-01 00:00 archives/evil -> /etc/passwd").isOk = false ∧
    (validateTarListingPure testContract "manifest.json\narchives/hard" "-rw-r--r-- 0/0 10 2026-01-01 00:00 manifest.json\nhrw-r--r-- 0/0 0 2026-01-01 00:00 archives/hard link to manifest.json").isOk = false ∧
    (validateTarListingPure testContract "manifest.json\narchives/fifo" "-rw-r--r-- 0/0 10 2026-01-01 00:00 manifest.json\nprw-r--r-- 0/0 0 2026-01-01 00:00 archives/fifo").isOk = false ∧
    (validateTarListingPure testContract "manifest.json\narchives/suid" "-rw-r--r-- 0/0 10 2026-01-01 00:00 manifest.json\n-rwsr-xr-x 0/0 10 2026-01-01 00:00 archives/suid").isOk = false ∧
    (validateTarListingPure testContract "manifest.json\n../escape" "-rw-r--r-- 0/0 10 2026-01-01 00:00 manifest.json\n-rw-r--r-- 0/0 10 2026-01-01 00:00 ../escape").isOk = false ∧
    (validateTarListingPure testContract "manifest.json\n/etc/passwd" "-rw-r--r-- 0/0 10 2026-01-01 00:00 manifest.json\n-rw-r--r-- 0/0 10 2026-01-01 00:00 /etc/passwd").isOk = false ∧
    (validateTarListingPure testContract "manifest.json\nnew-only.txt" "-rw-r--r-- 0/0 10 2026-01-01 00:00 manifest.json\n-rw-r--r-- 0/0 10 2026-01-01 00:00 new-only.txt").isOk = false ∧
    (validateTarListingPure testContract "manifest.json\nclosure/receipt.json" "-rw-r--r-- 0/0 10 2026-01-01 00:00 manifest.json\n-rw-r--r-- 0/0 10 2026-01-01 00:00 closure/receipt.json").isOk = false ∧
    (validateTarListingPure testContract "manifest.json\nmanifest.json" "-rw-r--r-- 0/0 10 2026-01-01 00:00 manifest.json\n-rw-r--r-- 0/0 10 2026-01-01 00:00 manifest.json").isOk = false := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

/-! ## 6. Manifest Admission Proofs (v2 Admitted, Legacy v1 & Incomplete Bundles Rejected) -/

private def validV2ManifestJson : Lean.Json :=
  Lean.Json.mkObj [
    ("schema", .str "lakeport.runtime-bundle/2"),
    ("contract_schema", .str "lakeport.runtime-bundle-contract/1"),
    ("version", .str "0.0.0-starter.1"),
    ("target", .str "linux-x64"),
    ("pins", Lean.Json.mkObj [
      ("lean", .str "4.35.0"),
      ("leanToolchain", .str "leanprover/lean4:v4.35.0"),
      ("emsdk", .str "3.1.44"),
      ("tailwind", .str "4.3.5")
    ]),
    ("capabilities", .arr #[.str "managed-web-sdk-v2", .str "closure-receipt-relocation"]),
    ("files", Lean.Json.mkObj [
      ("archives/libStd.a", .str sampleShaA),
      ("closure/archives/libComponentEntry2Closure.a", .str sampleShaB),
      ("closure/lib/LakeportStyle.olean", .str sampleShaC),
      ("webrt/build/leanrt/libleanrt.a", .str sampleShaC),
      ("webrt/build/init/libInit.a", .str sampleShaD)
    ])
  ]

private def validDiskFiles : Array (String × String) := #[
  ("manifest.json", sampleShaA),
  ("archives/libStd.a", sampleShaA),
  ("closure/archives/libComponentEntry2Closure.a", sampleShaB),
  ("closure/lib/LakeportStyle.olean", sampleShaC),
  ("webrt/build/leanrt/libleanrt.a", sampleShaC),
  ("webrt/build/init/libInit.a", sampleShaD)
]

theorem valid_v2_manifest_admitted :
    (validateBundleManifestPure testContract "linux-x64" validV2ManifestJson validDiskFiles).isOk = true := by
  rfl

theorem legacy_v1_manifest_rejected :
    let v1 := Lean.Json.mkObj [("schema", .str "lakeport.runtime-bundle/1")]
    (validateBundleManifestPure testContract "linux-x64" v1 validDiskFiles).isOk = false := by
  rfl

theorem repro2_wrong_schema_incomplete_bundle_rejected :
    let bad := Lean.Json.mkObj [("schema", .str "wrong/1")]
    let disk := #[("manifest.json", sampleShaA), ("new-only.txt", sampleShaB)]
    (validateBundleManifestPure testContract "linux-x64" bad disk).isOk = false := by
  rfl

theorem target_mismatch_manifest_rejected :
    (validateBundleManifestPure testContract "darwin-arm64" validV2ManifestJson validDiskFiles).isOk = false := by
  rfl

theorem stray_undeclared_disk_file_rejected :
    let withStray := validDiskFiles.push ("archives/stray.a", sampleShaA)
    (validateBundleManifestPure testContract "linux-x64" validV2ManifestJson withStray).isOk = false := by
  rfl

theorem corrupted_disk_file_sha_rejected :
    let corrupted := validDiskFiles.set! 1 ("archives/libStd.a", sampleShaB)
    (validateBundleManifestPure testContract "linux-x64" validV2ManifestJson corrupted).isOk = false := by
  rfl

/-! ## 7. Operator Config Preservation Proofs (Universal + Concrete) -/

/-- Universal theorem: `mergeAssocList` preserves EVERY existing entry `(k, v)`
    whose key `k` is not in `updates`. -/
theorem mergeAssocList_preserves_unrelated {α : Type}
    (existing updates : List (String × α)) (k : String) (v : α)
    (hMem : (k, v) ∈ existing)
    (hNotUpd : (updates.map Prod.fst).contains k = false) :
    (k, v) ∈ mergeAssocList existing updates := by
  unfold mergeAssocList
  apply List.mem_append_left
  rw [List.mem_filter]
  refine ⟨hMem, ?_⟩
  change (!(updates.map Prod.fst).contains k) = true
  rw [hNotUpd]
  rfl

theorem mergeToolchainConfigJson_preserves_operator_fields_and_shas :
    let existing := Lean.Json.mkObj [
      ("operatorCustomFlag", .str "keep-me"),
      ("leanTcDir", .str "/opt/lean-4.35.0"),
      ("sha256", Lean.Json.mkObj [
        ("/custom/operator/blob.a", .str sampleShaA)
      ])
    ]
    let merged := mergeToolchainConfigJson existing
      [("closureArchive", .str "/managed/closure.a")]
      [("/managed/closure.a", sampleShaB)]
    (merged.getObjValAs? String "operatorCustomFlag").toOption = some "keep-me" ∧
    (merged.getObjValAs? String "leanTcDir").toOption = some "/opt/lean-4.35.0" ∧
    (merged.getObjValAs? String "closureArchive").toOption = some "/managed/closure.a" ∧
    (match merged.getObjVal? "sha256" with
     | .ok shaObj =>
       (shaObj.getObjValAs? String "/custom/operator/blob.a").toOption == some sampleShaA &&
       (shaObj.getObjValAs? String "/managed/closure.a").toOption == some sampleShaB
     | .error _ => false) = true := by
  exact ⟨rfl, rfl, rfl, rfl⟩

/-! ## 8. WebAssembly `ar` Archive Inspection & Transaction Journal Validation Proofs -/

/-- Universal theorem: any archive shorter than 8 bytes is rejected by `validateWasmArArchiveBytes`. -/
theorem validateWasmArArchiveBytes_short_rejected (bs : ByteArray) (h : bs.size < 8) :
    (validateWasmArArchiveBytes bs).isOk = false := by
  unfold validateWasmArArchiveBytes
  simp [h, Except.isOk, Except.toBool]

private def validWasmArSample : ByteArray :=
  ByteArray.mk #[0x21, 0x3c, 0x61, 0x72, 0x63, 0x68, 0x3e, 0x0a, 0x6d, 0x6f, 0x64, 0x2e, 0x6f, 0x2f, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x31, 0x30, 0x30, 0x36, 0x34, 0x34, 0x20, 0x20, 0x38, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x60, 0x0a, 0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]

private def elfArSample : ByteArray :=
  ByteArray.mk #[0x21, 0x3c, 0x61, 0x72, 0x63, 0x68, 0x3e, 0x0a, 0x6d, 0x6f, 0x64, 0x2e, 0x6f, 0x2f, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x31, 0x30, 0x30, 0x36, 0x34, 0x34, 0x20, 0x20, 0x38, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x60, 0x0a, 0x7f, 0x45, 0x4c, 0x46, 0x02, 0x01, 0x01, 0x00]

private def bitcodeArSample : ByteArray :=
  ByteArray.mk #[0x21, 0x3c, 0x61, 0x72, 0x63, 0x68, 0x3e, 0x0a, 0x6d, 0x6f, 0x64, 0x2e, 0x6f, 0x2f, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x31, 0x30, 0x30, 0x36, 0x34, 0x34, 0x20, 0x20, 0x38, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x60, 0x0a, 0x42, 0x43, 0xc0, 0xde, 0x00, 0x00, 0x00, 0x00]

private def emptySymtabArSample : ByteArray :=
  ByteArray.mk #[0x21, 0x3c, 0x61, 0x72, 0x63, 0x68, 0x3e, 0x0a, 0x2f, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x30, 0x20, 0x20, 0x20, 0x20, 0x20, 0x31, 0x30, 0x30, 0x36, 0x34, 0x34, 0x20, 0x20, 0x34, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x60, 0x0a, 0x00, 0x00, 0x00, 0x00]

private def truncated9ByteArSample : ByteArray :=
  ByteArray.mk #[0x21, 0x3c, 0x61, 0x72, 0x63, 0x68, 0x3e, 0x0a, 0x58]

theorem wasm_ar_member_inspection_examples :
    (validateWasmArArchiveBytes validWasmArSample).isOk = true ∧
    (validateWasmArArchiveBytes elfArSample).isOk = false ∧
    (validateWasmArArchiveBytes bitcodeArSample).isOk = false ∧
    (validateWasmArArchiveBytes emptySymtabArSample).isOk = false ∧
    (validateWasmArArchiveBytes truncated9ByteArSample).isOk = false := by
  exact ⟨rfl, rfl, rfl, rfl, rfl⟩

theorem tx_journal_validation_rejects_malformed_and_escaped_paths :
    let tc := "/home/ubuntu/.cache/lakeport/toolchains"
    let badSchema := Lean.Json.mkObj [("schema", .str "wrong/1"), ("phase", .str "staged")]
    let badPhase := Lean.Json.mkObj [
      ("schema", .str "lakeport.runtime-tx-journal/2"),
      ("phase", .str "unknown_phase"),
      ("new_generation_name", .str "gen1"),
      ("prev_runtime_kind", .str "none"),
      ("prev_repo_kind", .str "none"),
      ("prev_config_existed", .bool false)
    ]
    let escapedGen := Lean.Json.mkObj [
      ("schema", .str "lakeport.runtime-tx-journal/1"),
      ("phase", .str "staged"),
      ("new_generation_dir", .str "/etc/passwd"),
      ("prev_runtime_kind", .str "none")
    ]
    let escapedCfgBk := Lean.Json.mkObj [
      ("schema", .str "lakeport.runtime-tx-journal/1"),
      ("phase", .str "committed"),
      ("new_generation_dir", .str (tc ++ "/runtime-generations/gen1")),
      ("prev_runtime_kind", .str "none"),
      ("prev_config_backup", .str "/etc/important")
    ]
    let validFresh := Lean.Json.mkObj [
      ("schema", .str "lakeport.runtime-tx-journal/2"),
      ("phase", .str "runtime_swapped"),
      ("new_generation_name", .str "0.0.0-starter.1-linux-x64-1"),
      ("prev_runtime_kind", .str "none"),
      ("prev_repo_kind", .str "none"),
      ("prev_config_existed", .bool false)
    ]
    (validateRuntimeTxJournalPure tc badSchema).isOk = false ∧
    (validateRuntimeTxJournalPure tc badPhase).isOk = false ∧
    (validateRuntimeTxJournalPure tc escapedGen).isOk = false ∧
    (validateRuntimeTxJournalPure tc escapedCfgBk).isOk = false ∧
    (validateRuntimeTxJournalPure tc validFresh).isOk = true := by
  exact ⟨rfl, rfl, rfl, rfl, rfl⟩

theorem duplicate_disk_file_rejected :
    let dupDisk := validDiskFiles.push ("archives/libStd.a", sampleShaB)
    (validateBundleManifestPure testContract "linux-x64" validV2ManifestJson dupDisk).isOk = false := by
  rfl

theorem parseTxPhase_toString_roundtrip (p : TxPhase) :
    parseTxPhase p.toString = .ok p := by
  cases p <;> rfl

theorem retiredRollbackJournal_validates_as_rolledBack :
    let tc := "/home/ubuntu/.lakeport/toolchains"
    let txSym : ValidatedTxJournal := {
      phase := .repoSwapped
      newGenName := "0.0.0-starter.1-linux-x64-1"
      prevRuntimeKind := .symlink
      prevRuntimeTarget := "runtime-generations/gen-prev"
      prevRuntimeBackupName := ""
      prevRepoKind := .symlink
      prevRepoTarget := "runtime/sdk"
      prevConfigExisted := true
      prevConfigBackupName := ".toolchain.json.backup.1"
    }
    let txDir : ValidatedTxJournal := {
      phase := .runtimeSwapped
      newGenName := "0.0.0-starter.1-linux-x64-2"
      prevRuntimeKind := .dir
      prevRuntimeTarget := ""
      prevRuntimeBackupName := "legacy-prev-2"
      prevRepoKind := .none
      prevRepoTarget := ""
      prevConfigExisted := false
      prevConfigBackupName := ""
    }
    validateRuntimeTxJournalPure tc (retiredRollbackJournal txSym) = .ok { txSym with phase := .rolledBack } ∧
    validateRuntimeTxJournalPure tc (retiredRollbackJournal txDir) = .ok { txDir with phase := .rolledBack } := by
  exact ⟨rfl, rfl⟩

/-! ## Exact Archive Object / Receipt Module Bijection -/

theorem closureObjectBijectionPure_sound (modules objects : List String)
    (h : closureObjectBijectionPure modules objects = true) :
    modules.Nodup ∧ objects.Nodup ∧
      objects.Perm (modules.map (fun name => name ++ ".o")) := by
  exact of_decide_eq_true h

theorem closure_object_bijection_productive_and_negative_witnesses :
    closureObjectBijectionPure ["One", "Two"] ["Two.o", "One.o"] = true ∧
    closureObjectBijectionPure ["One", "Two"] ["One.o", "Two.o", "Extra.o"] = false ∧
    closureObjectBijectionPure ["One", "Two"] ["One.o", "Two.o", "One.o"] = false ∧
    closureObjectBijectionPure ["One", "One", "Two"] ["One.o", "Two.o"] = false ∧
    closureObjectBijectionPure ["One", "Two"] ["One.o"] = false := by
  decide

#print axioms closureObjectBijectionPure_sound
#print axioms closure_object_bijection_productive_and_negative_witnesses

#print axioms validateWasmArArchiveBytes_short_rejected
#print axioms wasm_ar_member_inspection_examples
#print axioms tx_journal_validation_rejects_malformed_and_escaped_paths
#print axioms duplicate_disk_file_rejected
#print axioms parseTxPhase_toString_roundtrip
#print axioms retiredRollbackJournal_validates_as_rolledBack
#print axioms embedded_contract_is_json_object
#print axioms zero_sha_rejected
#print axioms valid_versions_accepted
#print axioms tag_injection_versions_rejected
#print axioms version_non_alnum_leading_rejected
#print axioms default_release_route_is_canonical_latest_download
#print axioms legacy_releases_download_override_normalizes
#print axioms explicit_raw_and_v_versions_route_identically
#print axioms file_base_url_supports_flat_layout
#print axioms unsafe_release_base_urls_rejected
#print axioms latest_resolves_unique_versioned_runtime_asset
#print axioms explicit_raw_and_v_resolve_from_checksums
#print axioms unversioned_runtime_asset_never_admitted
#print axioms ambiguous_latest_checksums_rejected
#print axioms malformed_duplicate_and_zero_checksums_rejected
#print axioms tar_non_regular_non_dir_always_rejected
#print axioms tar_unsafe_entries_rejected
#print axioms valid_v2_manifest_admitted
#print axioms legacy_v1_manifest_rejected
#print axioms repro2_wrong_schema_incomplete_bundle_rejected
#print axioms target_mismatch_manifest_rejected
#print axioms stray_undeclared_disk_file_rejected
#print axioms corrupted_disk_file_sha_rejected
#print axioms mergeAssocList_preserves_unrelated
#print axioms mergeToolchainConfigJson_preserves_operator_fields_and_shas

end LakeportCli.Setup.Proofs
