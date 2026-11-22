import LakeportVirtual

open LakeportVirtual

/-! ## 1. FenwickTree $O(\log N)$ Prefix Sum, Point Update & Lower-Bound Tests -/

def sampleHeights : Array Nat := #[40, 60, 80, 50, 120, 30, 90, 70]
def sampleFt : FenwickTree := FenwickTree.ofHeights sampleHeights

example : sampleFt.size = 8 := by decide
example : sampleFt.prefixSum 0 = 0 := by decide
example : sampleFt.prefixSum 1 = 40 := by decide
example : sampleFt.prefixSum 3 = 180 := by decide
example : sampleFt.totalHeight = 540 := by decide
example : sampleFt.indexAtOffset 0 = 0 := by decide
example : sampleFt.indexAtOffset 39 = 0 := by decide
example : sampleFt.indexAtOffset 40 = 1 := by decide
example : sampleFt.indexAtOffset 179 = 2 := by decide
example : sampleFt.indexAtOffset 180 = 3 := by decide
example : sampleFt.indexAtOffset 539 = 7 := by decide
example : sampleFt.indexAtOffset 999 = 8 := by decide

-- Point update: change item 2 from 80px to 150px (+70px)
def updatedFt : FenwickTree := sampleFt.update 2 150
example : updatedFt.itemHeight 2 = 150 := by decide
example : updatedFt.prefixSum 2 = 100 := by decide
example : updatedFt.prefixSum 3 = 250 := by decide
example : updatedFt.totalHeight = 610 := by decide
example : updatedFt.indexAtOffset 249 = 2 := by decide
example : updatedFt.indexAtOffset 250 = 3 := by decide

-- Prepend 3 items [100, 50, 75] => delta = 225px
def prependedPair : FenwickTree × Nat := sampleFt.prepend #[100, 50, 75]
example : prependedPair.2 = 225 := by decide
example : prependedPair.1.size = 11 := by decide
example : prependedPair.1.offsetOf 3 = 225 := by decide
example : prependedPair.1.totalHeight = 765 := by decide

/-! ## 2. VirtualList (10,000+ rows, variable height, sticky headers, prepend anchor, infinite scroll) -/

-- 10,000 fixed-height rows (56px each, 600px viewport, overscan 4)
def list10k : VirtualListState :=
  (VirtualListState.mkFixed 10000 56 600 4 .vertical #[0, 100, 200, 5000]).scrollToIndex 5000

example : list10k.scrollOffsetPx = 280000 := by decide
example : list10k.computeRange.startIdx = 4996 := by decide
example : list10k.computeRange.endIdx = 5015 := by decide
example : list10k.computeRange.mountedCount = 19 := by decide
example : list10k.computeRange.leadingSpacerPx + list10k.computeRange.visibleExtentPx +
          list10k.computeRange.trailingSpacerPx = 560000 := by decide

-- Sticky header at scrollOffset of item 5000 resolves to section 5000
example : (list10k.computeStickyHeader 36).activeHeaderIdx = some 5000 := by decide
example : (list10k.computeStickyHeader 36).pushOffsetPx = 0 := by decide

-- Sticky header push-off when approaching section 100 (offset 5600) from scrollOffset 5580 (20px away < 36px)
def approachingList : VirtualListState :=
  (VirtualListState.mkFixed 1000 56 600 2 .vertical #[0, 100]).setScrollOffset 5580
example : (approachingList.computeStickyHeader 36).activeHeaderIdx = some 0 := by decide
example : (approachingList.computeStickyHeader 36).pushOffsetPx = 16 := by decide

-- Prepend 50 chat messages (fixed 56px each => +2800px scroll anchor, shifts anchor item 5000 -> 5050)
def prepended10k : VirtualListState := list10k.prependItems (Array.replicate 50 56)
example : prepended10k.count = 10050 := by decide
example : prepended10k.scrollOffsetPx = 282800 := by decide
example : prepended10k.offsetOf 5050 = 282800 := by decide
example : prepended10k.anchorEpoch = 1 := by decide
example : prepended10k.lastAnchorDeltaPx = 2800 := by decide

-- Variable-height measurement update above viewport anchors scrollOffset cleanly
def varList : VirtualListState :=
  (VirtualListState.mkVariable #[50, 50, 80, 120, 60, 60] 50 150 1).setScrollOffset 120
def varMeasured : VirtualListState := varList.measureItem 0 90 true -- item 0 at offset 0 < 120 grows +40px
example : varMeasured.scrollOffsetPx = 160 := by decide
example : varMeasured.totalExtentPx = 460 := by decide
example : varMeasured.computeRange.leadingSpacerPx + varMeasured.computeRange.visibleExtentPx +
          varMeasured.computeRange.trailingSpacerPx = 460 := by decide

-- onEndReached deduplicated firing
def nearEndList : VirtualListState :=
  (VirtualListState.mkFixed 100 50 500 2).setScrollOffset 4400
def endCheck1 := nearEndList.checkEndReached
def endCheck2 := endCheck1.2.checkEndReached
example : endCheck1.1 = true := by decide
example : endCheck2.1 = false := by decide -- deduplicated for count=100

-- VirtualGrid on 10,000 items (3 columns, 140px row + 12px gap)
def grid10k : VirtualGridConfig :=
  { itemCount := 10000, columns := 3, rowExtentPx := 140, rowGapPx := 12,
    scrollOffsetPx := 15200, viewportExtentPx := 608, overscanRows := 2 }
def gridR : VirtualGridRange := computeVirtualGridRange grid10k
example : gridR.startRow = 98 := by decide
example : gridR.endRow = 106 := by decide
example : gridR.endItem - gridR.startItem = 24 := by decide

/-! ## 3. Motion Interpolation & Reduced Motion Policy Tests -/

def fadeInterp : LinearInterp :=
  { inLo := 0, inHi := 200, outLo := 1000, outHi := 0,
    extrapolateLeft := .clamp, extrapolateRight := .clamp }

example : evalLinearInterp fadeInterp (-50) = 1000 := by decide
example : evalLinearInterp fadeInterp 100 = 500 := by decide
example : evalLinearInterp fadeInterp 350 = 0 := by decide
example : resolveForReducedMotion true (.withSpring 250 .bouncy) = .immediate 250 := by decide

/-! ## 4. Navigation (Interactive Stack Swipe-Back, Bottom Sheet Detents, SplitView) Tests -/

def navStack : InteractiveStackState String :=
  ((InteractiveStackState.ofRoot "home" .iosEdgeSwipe).push "feed").push "detail"

example : navStack.router.stackDepth = 3 := by decide
example : (navStack.beginEdgeSwipe.updateBackProgress 200 |>.finishEdgeSwipe 0).router.stackTop = "detail" := by decide
example : (navStack.beginEdgeSwipe.updateBackProgress 400 |>.finishEdgeSwipe 0).router.stackTop = "feed" := by decide
example : (navStack.beginEdgeSwipe.updateBackProgress 100 |>.finishEdgeSwipe 800).router.stackTop = "feed" := by decide
example : (navStack.beginEdgeSwipe.updateBackProgress 1500).progressPermille = 1000 := by decide

def sheet0 : BottomSheetState := ({} : BottomSheetState).openAt 1
example : sheet0.isOpen = true := by decide
example : sheet0.activeDetentLabel = "Half" := by decide
example : (sheet0.finishDrag 100 (-400)).activeDetentIdx = 0 := by decide -- flung up to Full
example : (sheet0.finishDrag 430 0).isOpen = false := by decide -- dragged past dismiss threshold
example : (sheet0.finishDrag 250 950).isOpen = false := by decide -- high downward velocity dismisses

def split0 : SplitViewState := { viewportWidthPx := 1024, breakpointPx := 768 }
example : split0.isSplitActive = true := by decide
example : (split0.setViewportWidth 390).isSplitActive = false := by decide
example : split0.toggleSidebar.isSplitActive = false := by decide

/-! ## 5. System Chrome & Motion JSON Escaping + Strict Decoding Tests -/

def prefs : SystemPreferences :=
  { colorScheme := .dark, reducedMotion := true, safeArea := .iosPortrait }
example : useSafeAreaInsets prefs = SafeAreaInsets.iosPortrait := by decide
example : useReducedMotion prefs = true := by decide
example : (NativeMenuBar.mk [⟨"File", [⟨"new", "New", some "Cmd+N", true, false, false⟩]⟩]).encodeCompact =
          "File:New" := by decide

-- JSON string injection prevention (quotes, backslashes, newlines, tabs, control chars)
def trickyTitle : String :=
  "A \"quote\" \\ path\nline2\t" ++ String.singleton (Char.ofNat 0x07) ++ "\",\"transparent\":true"

def trickyTitlebar : WindowTitlebarConfig :=
  { title := trickyTitle, subtitle := some "Sub\\1\r\n\"ok\"", transparent := false, hiddenInset := true }

def encodedTitlebarJson : String := chromeSetTitlebarMethod.encodeReq trickyTitlebar

def trickyMenuBar : NativeMenuBar :=
  NativeMenuBar.mk [
    ⟨"File \"Main\"\n1", [⟨"id\\1", "Open\t\"File\"", some "Ctrl+\\O", true, false, false⟩]⟩
  ]
def encodedMenuBarJson : String := chromeSetMenuBarMethod.encodeReq trickyMenuBar

def samplePrefsJson : String :=
  "{\"colorScheme\":\"light\",\"reducedMotion\":true,\"highContrast\":true,\"displayRefreshHz\":60,\"safeArea\":{\"top\":44,\"right\":0,\"bottom\":34,\"left\":0}}"

def sampleCapsJson : String :=
  "{\"version\":1,\"driver\":\"linux-gtk4-rk4\",\"targetHz\":120,\"reducedMotionSupported\":true,\"sceneTransformHook\":true}"

-- Small kernel-checked proofs
example : Json.escapeString "a\"b\\c\n" = "a\\\"b\\\\c\\n" := by decide
example : chromeSetTitlebarMethod.decodeResp "{\"ok\":true}" = some true := by decide
example : chromeSetTitlebarMethod.decodeResp "{\"ok\":false}" = some false := by decide
example : chromeSetTitlebarMethod.decodeResp "{bad" = none := by decide

-- Full JSON round-trip, escaping, and strict decodeResp/decodeEvent verification
#eval show IO Unit from do
  let check (name : String) (ok : Bool) : IO Unit :=
    if !ok then throw (IO.userError s!"Test failed: {name}")
  -- Titlebar JSON escaping & injection resistance
  let tbParsed := Json.parse encodedTitlebarJson
  check "titlebar title roundtrip" (tbParsed.bind (fun v => v.getString? "title") == some trickyTitle)
  check "titlebar subtitle roundtrip" (tbParsed.bind (fun v => v.getString? "subtitle") == some "Sub\\1\r\n\"ok\"")
  check "titlebar transparent not injected" (tbParsed.bind (fun v => v.getBool? "transparent") == some false)
  check "titlebar hiddenInset" (tbParsed.bind (fun v => v.getBool? "hiddenInset") == some true)
  -- Control char 0x07 escaped as \u0007
  check "control char escaped" ((encodedTitlebarJson.splitOn "\\u0007").length == 2)
  -- NativeMenuBar JSON escaping
  check "menu bar valid JSON" (Json.parse encodedMenuBarJson).isSome
  -- Chrome decodeResp parses real JSON and rejects malformed JSON
  check "titlebar ack true" (chromeSetTitlebarMethod.decodeResp "{\"applied\":true,\"platform\":\"linux\"}" == some true)
  check "titlebar ack false" (chromeSetTitlebarMethod.decodeResp "{\"applied\":false,\"error\":\"UNSUPPORTED\"}" == some false)
  check "titlebar ack ok" (chromeSetTitlebarMethod.decodeResp "{\"ok\":true}" == some true)
  check "titlebar reject non-json" (chromeSetTitlebarMethod.decodeResp "not json at all" == none)
  check "titlebar reject truncated" (chromeSetTitlebarMethod.decodeResp "{\"applied\":true" == none)
  check "titlebar reject wrong type" (chromeSetTitlebarMethod.decodeResp "{\"applied\":\"yes\"}" == none)
  check "statusBar ack false" (chromeSetStatusBarMethod.decodeResp "{\"applied\":false}" == some false)
  check "menuBar reject broken" (chromeSetMenuBarMethod.decodeResp "{broken" == none)
  -- SystemPreferences JSON decode
  let expectedPrefs : SystemPreferences :=
    { colorScheme := .light, reducedMotion := true, highContrast := true,
      displayRefreshHz := 60, safeArea := ⟨44, 0, 34, 0⟩ }
  check "prefs valid" (chromePreferencesMethod.decodeResp samplePrefsJson == some expectedPrefs)
  check "prefs stream valid" (chromePreferencesStream.decodeEvent samplePrefsJson == some expectedPrefs)
  check "prefs reject invalid scheme" (chromePreferencesMethod.decodeResp "{\"colorScheme\":\"neon\",\"reducedMotion\":false}" == none)
  check "prefs reject malformed" (chromePreferencesMethod.decodeResp "{invalid" == none)
  -- Motion capabilities & setReducedMotion & discrete events JSON decode
  let expectedCaps : MotionCapabilities :=
    { version := 1, driver := "linux-gtk4-rk4", targetHz := 120,
      reducedMotionSupported := true, sceneTransformHook := true }
  check "motion caps valid" (motionCapabilitiesMethod.decodeResp sampleCapsJson == some expectedCaps)
  check "motion caps reject missing" (motionCapabilitiesMethod.decodeResp "{\"driver\":\"only-driver\"}" == none)
  check "motion caps reject malformed" (motionCapabilitiesMethod.decodeResp "malformed{json" == none)
  check "reducedMotion true" (motionSetReducedMotionMethod.decodeResp "{\"ok\":true,\"reducedMotion\":true}" == some true)
  check "reducedMotion false" (motionSetReducedMotionMethod.decodeResp "{\"ok\":true,\"reducedMotion\":false}" == some false)
  check "reducedMotion reject ok=false" (motionSetReducedMotionMethod.decodeResp "{\"ok\":false,\"reducedMotion\":true}" == none)
  check "reducedMotion reject malformed" (motionSetReducedMotionMethod.decodeResp "not-json" == none)
  check "event springSettled" (motionEventsStream.decodeEvent "{\"type\":\"springSettled\",\"sourceId\":\"s3:x\",\"value\":12.5}" == some (.springSettled 3 12500))
  check "event detentChanged" (motionEventsStream.decodeEvent "{\"type\":\"detentChanged\",\"surfaceId\":2,\"detentIdx\":1,\"value\":300}" == some (.detentChanged 2 1 300))
  check "event swipeDetected" (motionEventsStream.decodeEvent "{\"type\":\"swipeDetected\",\"surfaceId\":4,\"direction\":-1}" == some (.swipeDetected 4 (-1)))
  check "event reject unknown" (motionEventsStream.decodeEvent "{\"type\":\"unknownEvent\",\"surfaceId\":1}" == none)
  check "event reject malformed" (motionEventsStream.decodeEvent "{truncated" == none)
  IO.println "[PASS] Chrome & Motion JSON escaping and strict decodeResp/decodeEvent tests passed"

/-! ## 6. Axiom Closure Audits (must use only standard Lean axioms, ZERO `sorryAx`!) -/

#print axioms FenwickTree.specPrefixSum_le_total
#print axioms FenwickTree.specPrefixSum_mono
#print axioms FenwickTree.specPrefixSum_prepend
#print axioms FenwickTree.lowbit_pos_of_pos
#print axioms computeFixedRange_bounds
#print axioms computeFixedRange_conservation
#print axioms computeFixedRange_mounted_bounded
#print axioms computeVariableRange_bounds
#print axioms computeVariableRange_conservation
#print axioms prependItems_fixed_preserves_anchor
#print axioms computeVirtualGridRange_bounds
#print axioms computeVirtualGridRange_conservation
#print axioms resolveForReducedMotion_true_is_immediate
#print axioms evalLinearInterp_clamp_left
#print axioms evalLinearInterp_clamp_right
#print axioms InteractiveStackState.commitSwipeBack_decreases
#print axioms InteractiveStackState.cancelSwipeBack_preserves_router
#print axioms InteractiveStackState.updateBackProgress_le_1000
#print axioms BottomSheetState.snapTo_detent_in_bounds
#print axioms BottomSheetState.nonDismissible_finishDrag_stays_open
#print axioms SplitViewState.compact_never_split
