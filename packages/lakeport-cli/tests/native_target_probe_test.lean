import LakeportCli.NativeOpt
open LakeportCli.NativeOpt

private def facts (arch pointer model : String) : String :=
  "#define __ELF__ 1\n#define __STDC__ 1\n#define __SIZEOF_POINTER__ " ++ pointer ++
  "\n#define " ++ arch ++ " 1\n" ++ model
private def lp64 := "#define __LP64__ 1\n"
private def ilp32 := "#define __ILP32__ 1\n"

-- Explicit expected object class/machine contracts, not nominal-label inference.
#guard nativeElfTargetFromMacros (facts "__x86_64__" "8" lp64) == some ⟨2, 62⟩
#guard nativeElfTargetFromMacros (facts "__i386__" "4" ilp32) == some ⟨1, 3⟩
#guard nativeElfTargetFromMacros (facts "__x86_64__" "4" ilp32) == some ⟨1, 62⟩
#guard nativeElfTargetFromMacros (facts "__aarch64__" "8" lp64) == some ⟨2, 183⟩
#guard nativeElfTargetFromMacros (facts "__arm__" "4" ilp32) == some ⟨1, 40⟩
#guard nativeElfTargetFromMacros (facts "__i386__" "4" ilp32 ++
  "#define UNRELATED_INCLUDE_PATH /ndk/prebuilt/linux-x86_64/include\n") == some ⟨1, 3⟩

#guard nativeElfTargetFromMacros "" == none
#guard nativeElfTargetFromMacros "#define __x86_64__ 1\n" == none
#guard nativeElfTargetFromMacros (facts "__x86_64__" "8" lp64 ++ "#define __i386__ 1\n") == none
#guard nativeElfTargetFromMacros (facts "__aarch64__" "8" lp64 ++ "#define __arm__ 1\n") == none
#guard nativeElfTargetFromMacros (facts "__x86_64__" "8" lp64 ++ ilp32) == none
#guard nativeElfTargetFromMacros (facts "__x86_64__" "8" lp64 ++ "#define __SIZEOF_POINTER__ 4\n") == none
#guard nativeElfTargetFromMacros (facts "__x86_64__" "8" lp64 ++ "#define __cplusplus 202302L\n") == none
#guard nativeElfTargetFromMacros (facts "__i386__" "8" lp64) == none
#guard nativeElfTargetFromMacros (facts "__aarch64__" "4" ilp32) == none
#guard nativeElfTargetFromMacros (facts "__x86_64__" "4" "") == none
#guard nativeElfTargetFromMacros (facts "__x86_64__" "16" lp64) == none
#guard nativeElfTargetFromMacros (facts "__riscv" "8" lp64) == none
#guard nativeElfTargetFromMacros (facts "__x86_64__" "8" lp64 ++ "unexpected wrapper banner\n") == none
#guard nativeElfTargetFromMacros (facts "__x86_64__" "8" lp64 ++ "#define __ELF__ 0\n") == none

#guard nativeElfTargetMatchesTag "linux-release" ⟨2, 62⟩
#guard nativeElfTargetMatchesTag "linux-debug" ⟨1, 3⟩
#guard nativeElfTargetMatchesTag "linux-release" ⟨1, 62⟩
#guard nativeElfTargetMatchesTag "android-arm64-v8a" ⟨2, 183⟩
#guard nativeElfTargetMatchesTag "android-armeabi-v7a" ⟨1, 40⟩
#guard nativeElfTargetMatchesTag "android-x86" ⟨1, 3⟩
#guard nativeElfTargetMatchesTag "android-x86_64" ⟨2, 62⟩
#guard !(nativeElfTargetMatchesTag "android-x86" ⟨2, 62⟩)
#guard !(nativeElfTargetMatchesTag "android-x86_64" ⟨1, 62⟩)
#guard !(nativeElfTargetMatchesTag "linux-release" ⟨0, 0⟩)
#guard !(nativeElfTargetMatchesTag "unknown-profile" ⟨2, 62⟩)
#guard nativeElfProbeArgs #["-m32", "-I", "/ndk/prebuilt/linux-x86_64/include"] ==
  #["-x", "c", "-m32", "-I", "/ndk/prebuilt/linux-x86_64/include", "-E", "-dM", "-"]
#guard (NativeElfTarget.expectedObjectTarget ⟨2, 62⟩) ==
  LakeportCli.WasmCache.ExpectedObjTarget.elfRel (some 2) (some 62)
