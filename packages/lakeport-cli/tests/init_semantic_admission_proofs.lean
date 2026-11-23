import LakeportCli.InitSemanticSpec
import LakeportCli.InitCParser
import LakeportCli.InitSemanticPlanner
import LakeportCli.WasmCache
import LakeportCli.NativeOpt

/-! # Initializer Semantic Admission Proof & Axiom Audit Suite (Compiled Wave)

Run in the separate compiled wave via:
```bash
LEAN_PATH="$BUILD_DIR/olean" "$TC/bin/lean" --root=packages/lakeport-cli/src \
  packages/lakeport-cli/tests/init_semantic_admission_proofs.lean
```
Every `#print axioms` output MUST contain ONLY standard Lean axioms
(`propext`, `Quot.sound`, `Classical.choice` or empty) — zero `sorryAx`,
zero custom axioms, zero `Lean.ofReduceBool`, zero `Lean.trustCompiler`. -/

open LakeportCli.InitSemanticSpec
open LakeportCli.InitCParser
open LakeportCli.InitSemanticPlanner
open LakeportCli.WasmCache
open LakeportCli.NativeOpt

-- 1. Core simulation & operational trace preservation (InitSemanticSpec)
#check @prunePreservesSimInvariantStrong
#print axioms prunePreservesSimInvariantStrong

#check @prunePreservesAdmissibleSeq
#print axioms prunePreservesAdmissibleSeq

#check @prunePreservesAdmissibleObservableTrace
#print axioms prunePreservesAdmissibleObservableTrace

#check @prunePreservesObservableTrace_of_allInertStubbed
#print axioms prunePreservesObservableTrace_of_allInertStubbed

-- 2. Observed compile recipe & section audit receipt soundness (InitSemanticSpec)
#check @isDisallowedCompilerFlag_rejects_macro_D
#print axioms isDisallowedCompilerFlag_rejects_macro_D

#check @deriveCModeVerified_rejects_cpp_driver
#print axioms deriveCModeVerified_rejects_cpp_driver

#check @deriveSectionAuditVerified_rejects_init_array
#print axioms deriveSectionAuditVerified_rejects_init_array

#check @buildVerifiedMemberReceipt_sound
#print axioms buildVerifiedMemberReceipt_sound

-- 3. Strict Lean 4.35 C parser fail-closed properties (InitCParser)
#check @parseGeneratedCUnit_rejects_lineSplice
#print axioms parseGeneratedCUnit_rejects_lineSplice

#check @parseGeneratedCUnit_stamps_parserVersion
#print axioms parseGeneratedCUnit_stamps_parserVersion

-- 4. VD-NFIE planner end-to-end soundness & fallback guarantees (InitSemanticPlanner)
#check @verifyComputedPlan_sound
#print axioms verifyComputedPlan_sound

#check @decideInitTreeshakeWith_sound
#print axioms decideInitTreeshakeWith_sound

#check @decideInitTreeshakeWith_manualDisable_fallback
#print axioms decideInitTreeshakeWith_manualDisable_fallback

#check @decideInitTreeshakeWith_empty_fallback
#print axioms decideInitTreeshakeWith_empty_fallback

#check @emitNonFlatteningCStubs_rejects_unguarded
#print axioms emitNonFlatteningCStubs_rejects_unguarded

-- 5. Content-addressed cache key injectivity & receipt soundness (WasmCache)
#check @encodeKeyFields_injective
#print axioms encodeKeyFields_injective

#check @encodeSymGraphKeyV4Preimage_injective
#print axioms encodeSymGraphKeyV4Preimage_injective

#check @encodeStubCacheKeyV3Preimage_injective
#print axioms encodeStubCacheKeyV3Preimage_injective

#check @validateObjectHeaderBytes_wasm_rejects_elf
#print axioms validateObjectHeaderBytes_wasm_rejects_elf

#check @validateObjectHeaderBytes_elf_rejects_wasm
#print axioms validateObjectHeaderBytes_elf_rejects_wasm

#check @scanWasmBinarySections_detects_start
#print axioms scanWasmBinarySections_detects_start

#check @validateStubReceiptV3Pure_sound
#print axioms validateStubReceiptV3Pure_sound

#check @validateStubReceiptV3Pure_rejects_obj_tamper
#print axioms validateStubReceiptV3Pure_rejects_obj_tamper

#check @validateStubReceiptV3Pure_rejects_compiler_change
#print axioms validateStubReceiptV3Pure_rejects_compiler_change

#check @validateStubReceiptV3Pure_rejects_header_change
#print axioms validateStubReceiptV3Pure_rejects_header_change

#check @validateStubReceiptV3Pure_rejects_desc_manifest_change
#print axioms validateStubReceiptV3Pure_rejects_desc_manifest_change

#check @validateSymGraphV4Lines_sound
#print axioms validateSymGraphV4Lines_sound

#check @validateSymGraphV4Lines_rejects_bad_header
#print axioms validateSymGraphV4Lines_rejects_bad_header

-- 6. Native clean-env stability & Apple AWK deletion (NativeOpt)
#check @cleanEnvKeyDigest_independent_of_scratchTmp
#print axioms cleanEnvKeyDigest_independent_of_scratchTmp

#check @appleInitTreeshakeShellLines_no_awk_planner_default
#print axioms appleInitTreeshakeShellLines_no_awk_planner_default
