import LakeportHost.Renderer.Compatibility
import LakeportHost.Renderer.PhysicalPolicy
import LakeportHost.Renderer.Diff.BaseIndex

namespace Lakeport.Host.Renderer

def propsInputValue? : Props → Option String
  | .element props => props.input?.map (·.value)
  | _ => none

theorem propsInputValue_mapInputValue (node : TargetNode E F) (f : String → String) :
    propsInputValue? (node.mapInputValue f).props = node.input?.map (fun input => f input.2.1) := by
  cases node <;> try rfl
  rename_i p
  cases hc : p.content <;> simp [TargetNode.mapInputValue, TargetNode.props, TargetNode.input?,
    propsInputValue?, ViewApi.ElementProps.input?, ViewApi.ElementProps.map,
    ViewApi.ElementContent.map, hc]

theorem elementUpdate_success (s : HState) (id : NodeId)
    (before after : ViewApi.ElementProps Unit Unit) (observed effective : Option String) (semanticChanged : Bool := false)
    (hv : HValid s) (hp : s.forest.propsOf id = some (.element before))
    (hk : before.content.mountKey = after.content.mountKey) :
    ∃ done, runBatch s (elementUpdate id before after observed effective semanticChanged) = .ok done ∧
      done.forest.propsOf id = some (.element after) ∧
      (∀ other, other ≠ id → done.forest.propsOf other = s.forest.propsOf other) := by
  by_cases he : before = after ∧ observed = effective ∧ semanticChanged = false
  · obtain ⟨rfl, rfl, rfl⟩ := he
    exact ⟨s, by simp [elementUpdate, runBatch], hp, by intros; rfl⟩
  · let policy : ViewApi.ValueWrite := match after.input? with
      | some input => if observed == effective then .preserve else .write input.value
      | none => .preserve
    have hpolicy : validValueWrite after policy = true := by
      dsimp [policy]
      cases hi : after.input? <;> simp only [hi]
      · rfl
      · split <;> simp [validValueWrite, hi]
    have hcap := Host.Props.same_kind_allowsChildren (.element before) (.element after)
      (by simp [Host.Props.kind, elementCategory, hk])
    let done : HState := {s with forest := s.forest.changeProps id (.element after)}
    have hvd : HValid done := changeProps_valid s id (.element before) (.element after) hv hp
      (by rw [hcap])
    refine ⟨done, ?_, ?_, ?_⟩
    · have hop : elementUpdate id before after observed effective semanticChanged = [.setElement id after policy] := by
        simp [elementUpdate, policy, and_assoc, he]; rfl
      rw [hop]
      simp [runBatch, runOp, hp, optionOrError, hk, hpolicy, ViewApi.ElementProps.valid,
        hvd.2.2.2, done, bind, Except.bind, Except.pure, pure, Pure.pure]
    · exact HostForest.propsOf_changeProps_target s.forest id _ _ hv.2.1 hp
    · intro other hneq
      exact HostForest.propsOf_changeProps_other_all s.forest id other _ hv.2.1 hneq

/-- The two semantic authorities are symmetric. Physical observations retain
independent arguments; changing the execution baseline cannot change policy. -/
theorem elementUpdate_semantic_symmetry (id : NodeId)
    (actual observed target : ViewApi.ElementProps Unit Unit)
    (physical effective : Option String) :
    elementUpdate id observed target physical effective (actual != target) =
      elementUpdate id actual target physical effective (observed != target) := by
  by_cases ha : actual = target <;> by_cases ho : observed = target <;>
    by_cases hp : physical = effective <;> simp [elementUpdate, ha, ho, hp]

/-- The same earned setter executes from the actual full committed baseline,
without any agreement premise between semantic props and physical observation. -/
theorem elementUpdate_actual_success (s : HState) (id : NodeId)
    (actual observed target : ViewApi.ElementProps Unit Unit)
    (physical effective : Option String)
    (hv : HValid s) (hp : s.forest.propsOf id = some (.element actual))
    (hk : actual.content.mountKey = target.content.mountKey) :
    ∃ done, runBatch s
      (elementUpdate id observed target physical effective (actual != target)) = .ok done ∧
      done.forest.propsOf id = some (.element target) ∧
      (∀ other, other ≠ id → done.forest.propsOf other = s.forest.propsOf other) := by
  rw [elementUpdate_semantic_symmetry]
  exact elementUpdate_success s id actual target physical effective _ hv hp hk

open HostForest

namespace Complete

def propsDiff (semantic : HostForest) (physical : HostForest) (id : NodeId) (before after : Props) : List Op :=
  match before, after with
  | .element a, .element b => elementUpdate id a b (propsInputValue? before)
      ((physical.propsOf id).bind propsInputValue?)
      (semantic.propsOf id != some after)
  | _, _ => Renderer.propsDiff id before after

theorem propsDiff_success (semantic : HostForest) (physical : HostForest) (s : HState) (id : NodeId)
    (before after : Props) (hv : HValid s)
    (hp : s.forest.propsOf id = some before)
    (hk : propsKind before = propsKind after) :
    ∃ done, runBatch s (propsDiff semantic physical id before after) = .ok done ∧
      done.forest.propsOf id = some after ∧
      (∀ other, other ≠ id → done.forest.propsOf other = s.forest.propsOf other) := by
  cases before <;> cases after <;> simp [propsKind] at hk <;> try contradiction
  all_goals try (simpa only [propsDiff] using Renderer.propsDiff_success s id _ _ hv hp (by simpa [propsKind] using hk))
  exact elementUpdate_success s id _ _ _ _ _ hv hp hk

/-- Input observation may change element props, but never text props or the
mount key. This is an internal relation between the two execution baselines. -/
def SemanticBaseline (actual modeled : Props) : Prop :=
  actual = modeled ∨ ∃ a b, actual = .element a ∧ modeled = .element b ∧
    a.content.mountKey = b.content.mountKey

/-- The baseline relation is earned by observation capture for every node and
all text records, including absent records and composition metadata. -/
theorem SemanticBaseline_observedNode (records : List TextRecord)
    (label : NodeId × Segment × TargetNode E F) :
    SemanticBaseline label.2.2.props (observedNode records label).2.2.props := by
  obtain ⟨id, seg, node⟩ := label
  cases node with
  | text value => exact Or.inl rfl
  | element p =>
    apply Or.inr
    refine ⟨_, _, rfl, rfl, ?_⟩
    cases hc : p.content <;>
      simp [observedNode, TargetNode.mapInputValue, TargetNode.props,
        ViewApi.ElementProps.map, ViewApi.ElementContent.map, hc,
        ViewApi.ElementContent.mountKey]

/-- Execute the emitted modeled-old setter from its actual semantic authority.
The observation used for physical policy is deliberately unchanged. -/
theorem propsDiff_actual_success (semantic physical : HostForest) (s : HState)
    (id : NodeId) (actual modeled target : Props)
    (hv : HValid s) (hp : s.forest.propsOf id = some actual)
    (ha : semantic.propsOf id = some actual)
    (hr : SemanticBaseline actual modeled)
    (hk : propsKind actual = propsKind target) :
    ∃ done, runBatch s (propsDiff semantic physical id modeled target) = .ok done ∧
      done.forest.propsOf id = some target ∧
      (∀ other, other ≠ id → done.forest.propsOf other = s.forest.propsOf other) := by
  rcases hr with rfl | ⟨a, b, rfl, rfl, hmount⟩
  · exact propsDiff_success semantic physical s id _ _ hv hp hk
  · cases target with
    | text value => simp [propsKind] at hk
    | element target =>
      simp only [propsKind] at hk
      simp only [propsDiff, ha]
      have he : ((some (Props.element a)) != some (Props.element target)) =
          (a != target) := by
        simp [bne, Option.instBEq.beq, instBEqOfDecidableEq, BEq.beq]
      rw [he]
      exact elementUpdate_actual_success s id a b target _ _ hv hp
        (by simpa [elementCategory] using hk)

def setKeptLabels (semantic : HostForest) (physical old : HostForest) (labels : List (NodeId × Props)) : List Op :=
  labels.flatMap fun (id, props) =>
    match old.propsOf id with
    | none => []
    | some prior => propsDiff semantic physical id prior props

def setKept (semantic : HostForest) (physical old new : HostForest) : List Op := setKeptLabels semantic physical old new.labels

theorem setKeptLabels_setters (semantic : HostForest) (physical old : HostForest)
    (labels : List (NodeId × Props)) (op : Op)
    (h : op ∈ setKeptLabels semantic physical old labels) : IsSetter op := by
  unfold setKeptLabels at h
  obtain ⟨⟨id, props⟩, _, hop⟩ := List.mem_flatMap.mp h
  cases hp : old.propsOf id with
  | none => simp [hp] at hop
  | some prior =>
    simp only [hp] at hop
    cases prior <;> cases props <;> simp only [propsDiff] at hop
    all_goals try (exact Renderer.propsDiff_setters id _ _ op hop)
    unfold elementUpdate at hop
    split at hop <;> split at hop <;> simp_all [IsSetter]

theorem setKeptLabels_success (semantic : HostForest) (physical : HostForest) (old : HostForest)
    (labels : List (NodeId × Host.Props)) (s : HState)
    (hv : HValid s) (hnodup : (labels.map Prod.fst).Nodup)
    (hkept : ∀ a ∈ labels, ∀ prior, old.propsOf a.1 = some prior →
      s.forest.propsOf a.1 = some prior ∧ propsKind prior = propsKind a.2)
    (hfresh : ∀ a ∈ labels, old.propsOf a.1 = none →
      s.forest.propsOf a.1 = some a.2) :
    ∃ done, runBatch s (setKeptLabels semantic physical old labels) = .ok done ∧
      (∀ a ∈ labels, done.forest.propsOf a.1 = some a.2) ∧
      (∀ id, id ∉ labels.map Prod.fst →
        done.forest.propsOf id = s.forest.propsOf id) := by
  induction labels generalizing s with
  | nil =>
    exact ⟨s, by simp [setKeptLabels], by simp, by intros; rfl⟩
  | cons a rest ih =>
    obtain ⟨hnot, htailnodup⟩ := List.nodup_cons.mp hnodup
    have hheadKept := hkept a (by simp)
    have hheadFresh := hfresh a (by simp)
    let one := match old.propsOf a.1 with
      | none => []
      | some prior => propsDiff semantic physical a.1 prior a.2
    have hone : ∃ mid, runBatch s one = .ok mid ∧
        mid.forest.propsOf a.1 = some a.2 ∧
        (∀ id, id ≠ a.1 → mid.forest.propsOf id = s.forest.propsOf id) := by
      cases hp : old.propsOf a.1 with
      | none => exact ⟨s, by simp [one, hp], hheadFresh hp, by intros; rfl⟩
      | some prior =>
        obtain ⟨hcurrent, hkind⟩ := hheadKept prior hp
        simpa [one, hp] using propsDiff_success semantic physical s a.1 prior a.2 hv hcurrent hkind
    obtain ⟨mid, hrunOne, hhead, hframeOne⟩ := hone
    have hvalidMid : HValid mid := runBatch_valid s mid one hv hrunOne
    have hkeptTail : ∀ b ∈ rest, ∀ prior,
        old.propsOf b.1 = some prior →
        mid.forest.propsOf b.1 = some prior ∧
          propsKind prior = propsKind b.2 := by
      intro b hb prior hp
      have hneq : b.1 ≠ a.1 := by
        intro heq
        exact hnot (List.mem_map.mpr ⟨b, hb, heq⟩)
      obtain ⟨hcurrent, hkind⟩ := hkept b (by simp [hb]) prior hp
      exact ⟨(hframeOne b.1 hneq).trans hcurrent, hkind⟩
    have hfreshTail : ∀ b ∈ rest, old.propsOf b.1 = none →
        mid.forest.propsOf b.1 = some b.2 := by
      intro b hb hp
      have hneq : b.1 ≠ a.1 := by
        intro heq
        exact hnot (List.mem_map.mpr ⟨b, hb, heq⟩)
      exact (hframeOne b.1 hneq).trans (hfresh b (by simp [hb]) hp)
    obtain ⟨done, hrunRest, htargetRest, hframeRest⟩ :=
      ih mid hvalidMid htailnodup hkeptTail hfreshTail
    refine ⟨done, ?_, ?_, ?_⟩
    · simpa [setKeptLabels, one, runBatch_append, hrunOne,
        bind, Except.bind] using hrunRest
    · intro b hb
      rcases List.mem_cons.mp hb with hsame | hrest
      · subst b
        exact (hframeRest a.1 hnot).trans hhead
      · exact htargetRest b hrest
    · intro id houtside
      have hid : id ≠ a.1 := by
        intro heq
        exact houtside (by simp [heq])
      have htail : id ∉ rest.map Prod.fst := by
        intro hm
        exact houtside (by simp [hm])
      exact (hframeRest id htail).trans (hframeOne id hid)


theorem setKeptLabels_actual_success (semantic : HostForest) (physical : HostForest) (old : HostForest)
    (labels : List (NodeId × Host.Props)) (s : HState)
    (hv : HValid s) (hnodup : (labels.map Prod.fst).Nodup)
    (hkept : ∀ a ∈ labels, ∀ prior, old.propsOf a.1 = some prior →
      ∃ actual, s.forest.propsOf a.1 = some actual ∧
        semantic.propsOf a.1 = some actual ∧ SemanticBaseline actual prior ∧
        propsKind actual = propsKind a.2)
    (hfresh : ∀ a ∈ labels, old.propsOf a.1 = none →
      s.forest.propsOf a.1 = some a.2) :
    ∃ done, runBatch s (setKeptLabels semantic physical old labels) = .ok done ∧
      (∀ a ∈ labels, done.forest.propsOf a.1 = some a.2) ∧
      (∀ id, id ∉ labels.map Prod.fst →
        done.forest.propsOf id = s.forest.propsOf id) := by
  induction labels generalizing s with
  | nil =>
    exact ⟨s, by simp [setKeptLabels], by simp, by intros; rfl⟩
  | cons a rest ih =>
    obtain ⟨hnot, htailnodup⟩ := List.nodup_cons.mp hnodup
    have hheadKept := hkept a (by simp)
    have hheadFresh := hfresh a (by simp)
    let one := match old.propsOf a.1 with
      | none => []
      | some prior => propsDiff semantic physical a.1 prior a.2
    have hone : ∃ mid, runBatch s one = .ok mid ∧
        mid.forest.propsOf a.1 = some a.2 ∧
        (∀ id, id ≠ a.1 → mid.forest.propsOf id = s.forest.propsOf id) := by
      cases hp : old.propsOf a.1 with
      | none => exact ⟨s, by simp [one, hp], hheadFresh hp, by intros; rfl⟩
      | some prior =>
        obtain ⟨actual, hcurrent, ha, hr, hkind⟩ := hheadKept prior hp
        simpa [one, hp] using propsDiff_actual_success semantic physical s a.1 actual prior a.2 hv hcurrent ha hr hkind
    obtain ⟨mid, hrunOne, hhead, hframeOne⟩ := hone
    have hvalidMid : HValid mid := runBatch_valid s mid one hv hrunOne
    have hkeptTail : ∀ b ∈ rest, ∀ prior,
        old.propsOf b.1 = some prior →
        ∃ actual, mid.forest.propsOf b.1 = some actual ∧
          semantic.propsOf b.1 = some actual ∧ SemanticBaseline actual prior ∧
          propsKind actual = propsKind b.2 := by
      intro b hb prior hp
      have hneq : b.1 ≠ a.1 := by
        intro heq
        exact hnot (List.mem_map.mpr ⟨b, hb, heq⟩)
      obtain ⟨actual, hcurrent, ha, hr, hkind⟩ := hkept b (by simp [hb]) prior hp
      exact ⟨actual, (hframeOne b.1 hneq).trans hcurrent, ha, hr, hkind⟩
    have hfreshTail : ∀ b ∈ rest, old.propsOf b.1 = none →
        mid.forest.propsOf b.1 = some b.2 := by
      intro b hb hp
      have hneq : b.1 ≠ a.1 := by
        intro heq
        exact hnot (List.mem_map.mpr ⟨b, hb, heq⟩)
      exact (hframeOne b.1 hneq).trans (hfresh b (by simp [hb]) hp)
    obtain ⟨done, hrunRest, htargetRest, hframeRest⟩ :=
      ih mid hvalidMid htailnodup hkeptTail hfreshTail
    refine ⟨done, ?_, ?_, ?_⟩
    · simpa [setKeptLabels, one, runBatch_append, hrunOne,
        bind, Except.bind] using hrunRest
    · intro b hb
      rcases List.mem_cons.mp hb with hsame | hrest
      · subst b
        exact (hframeRest a.1 hnot).trans hhead
      · exact htargetRest b hrest
    · intro id houtside
      have hid : id ≠ a.1 := by
        intro heq
        exact houtside (by simp [heq])
      have htail : id ∉ rest.map Prod.fst := by
        intro hm
        exact houtside (by simp [hm])
      exact (hframeRest id htail).trans (hframeOne id hid)


/-- Ordered identity skeleton, independent of semantic properties. -/
def skeleton (f : HostForest) : Forest NodeId := f.map Prod.fst

theorem skeleton_observations (a b : HostForest) (h : skeleton a = skeleton b) :
    a.rootIds = b.rootIds ∧ ∀ id, a.kidsOf id = b.kidsOf id := by
  have roots : ∀ a b : HostForest, skeleton a = skeleton b → a.rootIds = b.rootIds := by
    intro a
    induction a with
    | nil => intro b h; cases b <;> simp_all [skeleton, Forest.map, rootIds]
    | node x k r ik ir =>
      intro b h
      cases b with
      | nil => simp [skeleton, Forest.map] at h
      | node y l t =>
        simp only [skeleton, Forest.map, Forest.node.injEq] at h
        simp [rootIds, h.1, ir t h.2.2]
  refine ⟨roots a b h, ?_⟩
  induction a generalizing b with
  | nil => cases b <;> simp_all [skeleton, Forest.map, kidsOf]
  | node x k r ik ir =>
    cases b with
    | nil => simp [skeleton, Forest.map] at h
    | node y l t =>
      simp only [skeleton, Forest.map, Forest.node.injEq] at h
      intro id
      simp [kidsOf, h.1, roots k l h.2.1, ik l h.2.1, ir t h.2.2]

theorem skeleton_ids (a b : HostForest) (h : skeleton a = skeleton b) : a.ids = b.ids := by
  exact (Forest.labels_map Prod.fst a).symm.trans
    ((congrArg Forest.labels h).trans (Forest.labels_map Prod.fst b))

theorem skeleton_remove_trim (a b new : HostForest) (h : skeleton a = skeleton b) :
    removeAbsent a new = removeAbsent b new ∧
      skeleton (trim a new) = skeleton (trim b new) := by
  induction a generalizing b with
  | nil => cases b <;> simp_all [skeleton, Forest.map, removeAbsent, trim]
  | node x k r ik ir =>
    cases b with
    | nil => simp [skeleton, Forest.map] at h
    | node y l t =>
      simp only [skeleton, Forest.map, Forest.node.injEq] at h
      obtain ⟨hk, hkt⟩ := ik l h.2.1
      obtain ⟨hr, hrt⟩ := ir t h.2.2
      simp only [removeAbsent, trim, h.1, hk, hr]
      split <;> simp_all [skeleton, Forest.map]

theorem skeleton_append (a b : HostForest) (h : skeleton a = skeleton b)
    (label : NodeId × Props) : skeleton (a.append label) = skeleton (b.append label) := by
  induction a generalizing b with
  | nil => cases b <;> simp_all [skeleton, Forest.map, HostForest.append]
  | node x k r ik ir =>
    cases b with
    | nil => simp [skeleton, Forest.map] at h
    | node y l t =>
      simp only [skeleton, Forest.map, Forest.node.injEq] at h
      have hr := ir t h.2.2
      simpa only [HostForest.append, skeleton, Forest.map, h.1, h.2.1] using
        congrArg (fun z => Forest.node y.1 (l.map Prod.fst) z) hr

theorem skeleton_appendLabels (a b : HostForest) (h : skeleton a = skeleton b)
    (labels : List (NodeId × Props)) :
    skeleton (appendLabels a labels) = skeleton (appendLabels b labels) := by
  induction labels generalizing a b with
  | nil => exact h
  | cons x xs ih => exact ih _ _ (skeleton_append a b h x)

theorem compatible_base_setters_success (semantic : HostForest) (physical : HostForest) (old new : HState)
    (hc : Compatible old new) :
    ∃ after, runBatch old
      (removeAbsent old.forest new.forest ++
        createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest) =
      .ok after ∧
      (∀ a ∈ new.forest.labels, after.forest.propsOf a.1 = some a.2) ∧
      after.epoch = new.epoch ∧ after.nextId = new.nextId ∧
      after.capacity = new.capacity ∧
      (∀ id, after.forest.contains id = new.forest.contains id) ∧
      after.forest.rootIds =
        (appendLabels (trim old.forest new.forest)
          (freshLabels old.forest new.forest)).rootIds ∧
      (∀ id, after.forest.kidsOf id =
        (appendLabels (trim old.forest new.forest)
          (freshLabels old.forest new.forest)).kidsOf id) := by
  obtain ⟨base, hbase, hnext, hforest, hepoch, hcap⟩ :=
    compatible_remove_create_success old new hc
  have hvbase : HValid base :=
    runBatch_valid old base
      (removeAbsent old.forest new.forest ++ createFresh old.forest new.forest)
      hc.1 hbase
  obtain ⟨hkept, hfresh⟩ :=
    compatible_base_props_ready old new base hc hvbase hforest
  obtain ⟨after, hset, hprops, _⟩ :=
    setKeptLabels_success semantic physical old.forest new.forest.labels base hvbase
      hc.2.1.2.1 hkept hfresh
  have hsetters : ∀ op ∈ setKept semantic physical old.forest new.forest, IsSetter op := by
    intro op hop
    apply setKeptLabels_setters semantic physical old.forest new.forest.labels op
    simpa [setKept] using hop
  have hframe := runBatch_setters_frame base after
    (setKept semantic physical old.forest new.forest) hsetters
    (by simpa [setKept] using hset)
  refine ⟨after, ?_, hprops, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · rw [runBatch_append, hbase]
    simpa [setKept, bind, Except.bind] using hset
  · exact hframe.1.trans (hepoch.trans hc.2.2.1)
  · exact hframe.2.1.trans hnext
  · exact hframe.2.2.1.trans (hcap.trans hc.2.2.2.1)
  · intro id
    have hi := compatible_base_ids old new base hc hforest id
    have hmem : id ∈ after.forest.ids ↔ id ∈ new.forest.ids := by
      rw [hframe.2.2.2.1]
      exact hi
    simp [HostForest.contains, hmem]
  · simpa [hforest] using hframe.2.2.2.2.1
  · intro id
    simpa [hforest] using hframe.2.2.2.2.2 id


/-- Internal convergence: removals and creations depend on the ordered identity
skeleton; the kept traversal installs the full target labels on both baselines. -/
theorem actual_base_convergence (physical : HostForest) (actual modeled target : HState)
    (ha : Compatible actual target) (hm : Compatible modeled target)
    (hs : skeleton actual.forest = skeleton modeled.forest)
    (hr : ∀ id prior, modeled.forest.propsOf id = some prior →
      ∃ full, actual.forest.propsOf id = some full ∧ SemanticBaseline full prior) :
    ∃ base,
      runBatch modeled (removeAbsent modeled.forest target.forest ++
        createFresh modeled.forest target.forest ++
        setKept actual.forest physical modeled.forest target.forest) = .ok base ∧
      runBatch actual (removeAbsent modeled.forest target.forest ++
        createFresh modeled.forest target.forest ++
        setKept actual.forest physical modeled.forest target.forest) = .ok base := by
  have hi := skeleton_ids _ _ hs
  have hc : ∀ id, actual.forest.contains id = modeled.forest.contains id := by
    intro id; simp only [HostForest.contains, hi]
  have hcreate : createFresh actual.forest target.forest =
      createFresh modeled.forest target.forest := by simp only [createFresh, hc]
  have hfresh : freshLabels actual.forest target.forest =
      freshLabels modeled.forest target.forest := by simp only [freshLabels, hc]
  obtain ⟨hremove, htrim⟩ := skeleton_remove_trim _ _ target.forest hs
  obtain ⟨raw, hraw, hn, hf, he, hcap⟩ := compatible_remove_create_success actual target ha
  have hvraw := runBatch_valid _ _ _ ha.1 hraw
  obtain ⟨hkeep, hfreshReady⟩ := compatible_base_props_ready actual target raw ha hvraw hf
  have hready : ∀ a ∈ target.forest.labels, ∀ prior,
      modeled.forest.propsOf a.1 = some prior →
      ∃ full, raw.forest.propsOf a.1 = some full ∧
        actual.forest.propsOf a.1 = some full ∧ SemanticBaseline full prior ∧
        propsKind full = propsKind a.2 := by
    intro a hab prior hp
    obtain ⟨full, hfull, hrel⟩ := hr a.1 prior hp
    obtain ⟨hcurrent, hk⟩ := hkeep a hab full hfull
    exact ⟨full, hcurrent, hfull, hrel, hk⟩
  have hfready : ∀ a ∈ target.forest.labels, modeled.forest.propsOf a.1 = none →
      raw.forest.propsOf a.1 = some a.2 := by
    intro a hab hp
    apply hfreshReady a hab
    apply propsOf_none_of_contains_false
    rw [hc]
    exact contains_false_of_propsOf_none _ _ hm.1.2.1 hp
  obtain ⟨done, hdone, hlabels, _⟩ := setKeptLabels_actual_success actual.forest physical
    modeled.forest target.forest.labels raw hvraw hm.2.1.2.1 hready hfready
  have hsetters : ∀ op ∈ setKept actual.forest physical modeled.forest target.forest,
      IsSetter op := setKeptLabels_setters _ _ _ _
  have hframe := runBatch_setters_frame raw done _ hsetters hdone
  obtain ⟨base, hbase, hprops, heb, hnb, hcb, hcontains, hroot, hkids⟩ :=
    compatible_base_setters_success actual.forest physical modeled target hm
  have hvbase := runBatch_valid _ _ _ hm.1 hbase
  have hvdone := runBatch_valid _ _ _ hvraw hdone
  have hids : ∀ id, done.forest.contains id = target.forest.contains id := by
    intro id
    have hid := compatible_base_ids actual target raw ha hf id
    simp only [HostForest.contains]
    rw [hframe.2.2.2.1]
    apply Bool.eq_iff_iff.mpr
    simpa only [List.contains_iff_mem] using hid
  have hpropsDone := propsOf_eq_of_target_labels done target ha.2.1 hids hlabels
  have hpropsBase := propsOf_eq_of_target_labels base target hm.2.1 hcontains hprops
  have hshape := skeleton_appendLabels _ _ htrim (freshLabels modeled.forest target.forest)
  have hf' : raw.forest = appendLabels (trim actual.forest target.forest)
      (freshLabels modeled.forest target.forest) := by simpa only [hfresh] using hf
  rw [← hf'] at hshape
  obtain ⟨hroots, hkid⟩ := skeleton_observations _ _ hshape
  have hforest : done.forest = base.forest := by
    apply HostForest.ext_of_observations _ _ hvdone.2.1 hvbase.2.1
    · exact hframe.2.2.2.2.1.trans (hroots.trans hroot.symm)
    · intro id
      exact (hframe.2.2.2.2.2 id).trans ((hkid id).trans (hkids id).symm)
    · intro id; exact (hpropsDone id).trans (hpropsBase id).symm
  have heq : done = base := by
    cases done; cases base
    simp only [HState.mk.injEq] at *
    exact ⟨hframe.1.trans (he.trans (ha.2.2.1.trans heb.symm)),
      hframe.2.1.trans (hn.trans hnb.symm),
      hframe.2.2.1.trans (hcap.trans (ha.2.2.2.1.trans hcb.symm)), hforest⟩
  refine ⟨base, hbase, ?_⟩
  rw [runBatch_append, ← hremove, ← hcreate, hraw]
  simpa only [bind, Except.bind, heq, setKept] using hdone

theorem compatible_base_setters_edges (semantic : HostForest) (physical : HostForest) (old new after : HState)
    (hc : Compatible old new)
    (hrun : runBatch old
      (removeAbsent old.forest new.forest ++
        createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest) =
      .ok after) :
    ∀ parent child, DirectEdge after.forest parent child →
      DirectEdge new.forest parent child := by
  obtain ⟨result, hresult, _, _, _, _, _, _, hkids⟩ :=
    compatible_base_setters_success semantic physical old new hc
  rw [hrun] at hresult
  cases hresult
  have hvafter : HValid after := runBatch_valid old after _ hc.1 hrun
  intro parent child hedge
  obtain ⟨xs, hlookup, hmem⟩ :=
    kidsOf_of_directEdge after.forest parent child hvafter.2.1 hedge
  let base : HState := {old with forest := appendLabels (trim old.forest new.forest) (freshLabels old.forest new.forest)}
  have hbaseLookup : base.forest.kidsOf parent = some xs := by
    rw [← hkids]
    exact hlookup
  have hbaseEdge := directEdge_of_kidsOf_mem base.forest
    parent child xs hbaseLookup hmem
  exact compatible_base_edges old new base hc rfl parent child hbaseEdge


theorem compatible_base_invariant (semantic : HostForest) (physical : HostForest) (old new after : HState)
    (hc : Compatible old new)
    (hrun : runBatch old
      (removeAbsent old.forest new.forest ++
        createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest) =
      .ok after) : PlacementInvariant after new := by
  obtain ⟨result, hresult, hlabels, hepoch, hnext, hcap, hcontains,
    _, _⟩ := compatible_base_setters_success semantic physical old new hc
  rw [hrun] at hresult
  cases hresult
  have hvafter : HValid after := runBatch_valid old after _ hc.1 hrun
  exact ⟨hvafter, hepoch, hnext, hcap, hcontains,
    propsOf_eq_of_target_labels after new hc.2.1 hcontains hlabels,
    compatible_base_setters_edges semantic physical old new after hc hrun⟩


/-- Reference initial op sequence (unoptimized oracle definition). -/
def initialReference (semantic : HostForest) (physical old new : HostForest) : List Host.Op :=
  removeAbsent old new ++ createFresh old new ++ setKept semantic physical old new

/-- Indexed single-node prop diff sharing already-known `semantic = old` / `physical = old`
    equalities to skip redundant `TreeMap` lookups on kept elements. -/
def propsDiffFast (semIdx physIdx : PropsIndex) (sameSemOld samePhysOld : Bool)
    (id : NodeId) (before after : Props) : List Op :=
  match before, after with
  | .element a, .element b =>
      let physVal :=
        if samePhysOld then propsInputValue? before
        else (physIdx[id.serial]?).bind propsInputValue?
      let semChanged :=
        if sameSemOld then before != after
        else semIdx[id.serial]? != some after
      elementUpdate id a b (propsInputValue? before) physVal semChanged
  | _, _ => Renderer.propsDiff id before after

theorem propsDiffFast_eq (semIdx physIdx : PropsIndex) (semantic physical old : HostForest)
    (sameSemOld samePhysOld : Bool)
    (hSem : ∀ id, semIdx[id.serial]? = semantic.propsOf id)
    (hPhys : ∀ id, physIdx[id.serial]? = physical.propsOf id)
    (hSameSem : sameSemOld = true → semantic = old)
    (hSamePhys : samePhysOld = true → physical = old)
    (id : NodeId) (before after : Props)
    (hOld : old.propsOf id = some before) :
    propsDiffFast semIdx physIdx sameSemOld samePhysOld id before after =
      propsDiff semantic physical id before after := by
  cases before with
  | text _ => cases after <;> rfl
  | element a =>
    cases after with
    | text _ => rfl
    | element b =>
      simp only [propsDiffFast, propsDiff]
      have hPhysEq :
          (if samePhysOld then propsInputValue? (.element a)
           else (physIdx[id.serial]?).bind propsInputValue?) =
          (physical.propsOf id).bind propsInputValue? := by
        cases hsp : samePhysOld with
        | false => simp [hPhys]
        | true =>
          have hpeq := hSamePhys hsp
          subst hpeq
          simp [hOld]
      have hSemEq :
          (if sameSemOld then (Props.element a != Props.element b)
           else (semIdx[id.serial]? != some (Props.element b))) =
          (semantic.propsOf id != some (Props.element b)) := by
        cases hss : sameSemOld with
        | false => simp [hSem]
        | true =>
          have hseq := hSameSem hss
          subst hseq
          rw [hOld]
          simp [bne, Option.instBEq.beq, instBEqOfDecidableEq, BEq.beq]
      rw [hPhysEq, hSemEq]

/-- Tail-recursive indexed kept-setter pass that simultaneously checks kept-node
    mountKey/kind compatibility for `O(N log N)` base-state construction. -/
def setKeptCheckedRev (semIdx physIdx oldIdx : PropsIndex)
    (sameSemOld samePhysOld : Bool) :
    List (NodeId × Props) → List Op → Bool → List Op × Bool
  | [], rev, ok => (rev, ok)
  | (id, props) :: rest, rev, ok =>
      match oldIdx[id.serial]? with
      | none => setKeptCheckedRev semIdx physIdx oldIdx sameSemOld samePhysOld rest rev ok
      | some prior =>
          let ok1 := ok && (propsKind prior == propsKind props)
          let rev1 := (propsDiffFast semIdx physIdx sameSemOld samePhysOld id prior props).reverseAux rev
          setKeptCheckedRev semIdx physIdx oldIdx sameSemOld samePhysOld rest rev1 ok1

theorem setKeptCheckedRev_spec (semIdx physIdx oldIdx : PropsIndex)
    (semantic physical old : HostForest)
    (sameSemOld samePhysOld : Bool)
    (hSem : ∀ id, semIdx[id.serial]? = semantic.propsOf id)
    (hPhys : ∀ id, physIdx[id.serial]? = physical.propsOf id)
    (hOld : ∀ id, oldIdx[id.serial]? = old.propsOf id)
    (hSameSem : sameSemOld = true → semantic = old)
    (hSamePhys : samePhysOld = true → physical = old)
    (xs : List (NodeId × Props)) (rev : List Op) (ok : Bool) :
    (setKeptCheckedRev semIdx physIdx oldIdx sameSemOld samePhysOld xs rev ok).1 =
      (setKeptLabels semantic physical old xs).reverse ++ rev ∧
    ((setKeptCheckedRev semIdx physIdx oldIdx sameSemOld samePhysOld xs rev ok).2 = true →
      ok = true ∧
      ∀ a ∈ xs, ∀ prior, old.propsOf a.1 = some prior → propsKind prior = propsKind a.2) := by
  induction xs generalizing rev ok with
  | nil =>
    refine ⟨by simp [setKeptCheckedRev, setKeptLabels], fun h => ⟨h, fun _ ha => by simp at ha⟩⟩
  | cons b rest ih =>
    rcases b with ⟨id, props⟩
    simp only [setKeptCheckedRev, setKeptLabels, List.flatMap_cons, hOld id]
    cases hp : old.propsOf id with
    | none =>
      simp only [List.nil_append]
      obtain ⟨h1, h2⟩ := ih rev ok
      refine ⟨h1, fun hok => ?_⟩
      obtain ⟨hok0, hrest⟩ := h2 hok
      refine ⟨hok0, fun a ha prior hap => ?_⟩
      rcases List.mem_cons.mp ha with rfl | haRest
      · simp [hp] at hap
      · exact hrest a haRest prior hap
    | some p0 =>
      simp only
      have hpd := propsDiffFast_eq semIdx physIdx semantic physical old sameSemOld samePhysOld
        hSem hPhys hSameSem hSamePhys id p0 props hp
      rw [hpd]
      obtain ⟨h1, h2⟩ := ih ((propsDiff semantic physical id p0 props).reverseAux rev)
        (ok && (propsKind p0 == propsKind props))
      refine ⟨?_, ?_⟩
      · rw [h1, List.reverseAux_eq_append, List.reverse_append, List.append_assoc]
        rfl
      · intro hok
        obtain ⟨hok1, hrest⟩ := h2 hok
        simp only [Bool.and_eq_true, beq_iff_eq] at hok1
        refine ⟨hok1.1, fun a ha prior hap => ?_⟩
        rcases List.mem_cons.mp ha with rfl | haRest
        · rw [hp] at hap
          cases hap
          exact hok1.2
        · exact hrest a haRest prior hap

theorem setKept_self_of_nodup (f : HostForest) (hnodup : f.ids.Nodup) :
    setKept f f f f = [] := by
  unfold setKept setKeptLabels
  apply List.flatMap_eq_nil_iff.mpr
  intro a ha
  rcases a with ⟨id, props⟩
  have hp : f.propsOf id = some props := HostForest.propsOf_of_mem f id props hnodup ha
  dsimp only
  rw [hp]
  cases props with
  | text s => simp [propsDiff, Renderer.propsDiff]
  | element e =>
    simp [propsDiff, hp, elementUpdate]

/-- Single-pass indexed initial planner + exact `O(N log N)` base-state evaluator.
    - Builds each needed `PropsIndex` at most once (reusing identical forests via `forestEq`).
    - Prunes exact duplicate-free no-ops in a single index pass.
    - Computes the exact `runBatch old initial` base state in `O(N log N)` whenever linear
      validity/freshness/kind checks pass, failing closed to `runBatch` otherwise. -/
def emitFastCore (semantic physical : HostForest) (old new : HState) :
    List Host.Op × Except Host.HostErr HState :=
  let oldRes := indexForestCount old.forest
  let oldIdx := oldRes.idx
  let oldNoDup := oldIdx.size == oldRes.count
  let sameOldNew := forestEq old.forest new.forest
  let sameSemOld := forestEq semantic old.forest
  let samePhysOld := forestEq physical old.forest
  if sameOldNew && sameSemOld && samePhysOld && oldNoDup then
    ([], .ok old)
  else
    let (newIdx, newNoDup, newLabels) :=
      if sameOldNew then
        (oldIdx, oldNoDup, labelsFast old.forest)
      else
        let nr := indexAndLabels new.forest
        (nr.idx, nr.idx.size == nr.count, nr.labelsRev.reverse)
    let semIdx :=
      if sameSemOld then oldIdx
      else if forestEq semantic new.forest then newIdx
      else indexForest semantic
    let physIdx :=
      if samePhysOld then oldIdx
      else if forestEq physical new.forest then newIdx
      else if forestEq physical semantic then semIdx
      else indexForest physical
    let remRev :=
      if sameOldNew then [] else removeAbsentRev newIdx old.forest []
    let freshRev :=
      if sameOldNew then [] else freshLabelsRev oldIdx newLabels []
    let fresh := freshRev.reverse
    let remOps := remRev.reverse
    let creOps := fresh.map (fun a => Host.Op.create a.1 a.2)
    let (setRev, keptKindsOk) :=
      setKeptCheckedRev semIdx physIdx oldIdx sameSemOld samePhysOld newLabels [] true
    let setOps := setRev.reverse
    let remCreOps :=
      if creOps.isEmpty then remOps
      else if remOps.isEmpty then creOps
      else remOps ++ creOps
    let initial :=
      if setOps.isEmpty then remCreOps
      else if remCreOps.isEmpty then setOps
      else remCreOps ++ setOps
    let afterBase : Except Host.HostErr HState :=
      if initial.isEmpty then
        .ok old
      else if oldNoDup && decide (old.nextId ≤ old.capacity) &&
              checkSerialsAndLegal old.nextId old.forest then
        let (trimmed, keptClosed) :=
          if remOps.isEmpty then (old.forest, true)
          else trimCheckedIndexed newIdx old.forest
        if decide (old.nextId + fresh.length ≤ old.capacity) &&
           checkSerialRange fresh old.nextId then
          let afterCreate : HState :=
            { old with
              nextId := old.nextId + fresh.length
              forest := if fresh.isEmpty then trimmed else concatSiblings trimmed (ofLeafList fresh) }
          if setOps.isEmpty then
            .ok afterCreate
          else if setOps.length > 4 && newNoDup && keptClosed && keptKindsOk then
            let updatedTrimmed := updatePropsIndexed newIdx trimmed
            let finalForest :=
              if fresh.isEmpty then updatedTrimmed
              else concatSiblings updatedTrimmed (ofLeafList fresh)
            .ok { afterCreate with forest := finalForest }
          else
            runBatch afterCreate setOps
        else
          runBatch old initial
      else
        runBatch old initial
    (initial, afterBase)

/-- Standalone indexed initial-phase op planner (exact equality to `initialReference`). -/
def initialFast (semantic physical old new : HostForest) : List Host.Op :=
  let oldRes := indexForestCount old
  let oldIdx := oldRes.idx
  let oldNoDup := oldIdx.size == oldRes.count
  let sameOldNew := forestEq old new
  let sameSemOld := forestEq semantic old
  let samePhysOld := forestEq physical old
  if sameOldNew && sameSemOld && samePhysOld && oldNoDup then
    []
  else
    let (newIdx, newLabels) :=
      if sameOldNew then
        (oldIdx, labelsFast old)
      else
        let nr := indexAndLabels new
        (nr.idx, nr.labelsRev.reverse)
    let semIdx :=
      if sameSemOld then oldIdx
      else if forestEq semantic new then newIdx
      else indexForest semantic
    let physIdx :=
      if samePhysOld then oldIdx
      else if forestEq physical new then newIdx
      else if forestEq physical semantic then semIdx
      else indexForest physical
    let remOps := if sameOldNew then [] else (removeAbsentRev newIdx old []).reverse
    let creOps := if sameOldNew then [] else (createFreshRev oldIdx newLabels []).reverse
    let setOps := (setKeptCheckedRev semIdx physIdx oldIdx sameSemOld samePhysOld newLabels [] true).1.reverse
    let remCreOps :=
      if creOps.isEmpty then remOps
      else if remOps.isEmpty then creOps
      else remOps ++ creOps
    if setOps.isEmpty then remCreOps
    else if remCreOps.isEmpty then setOps
    else remCreOps ++ setOps

private theorem append_opt_eq (xs ys : List α) :
    (if ys.isEmpty then xs else if xs.isEmpty then ys else xs ++ ys) = xs ++ ys := by
  cases xs <;> cases ys <;> simp

private theorem fast_setKept_eq_updateProps (semantic physical : HostForest) (old new : HState)
    (afterCreate : HState) (newIdx : PropsIndex)
    (hOldValid : HValid old)
    (hNewNodup : new.forest.ids.Nodup)
    (hKeptClosed : HostForest.KeptClosed old.forest new.forest)
    (hNewIdx : ∀ id, newIdx[id.serial]? = new.forest.propsOf id)
    (hvAfter : HValid afterCreate)
    (hForest : afterCreate.forest = appendLabels (trim old.forest new.forest) (freshLabels old.forest new.forest))
    (hKinds : ∀ a ∈ new.forest.labels, ∀ prior, old.forest.propsOf a.1 = some prior →
      propsKind prior = propsKind a.2) :
    runBatch afterCreate (setKept semantic physical old.forest new.forest) =
      .ok { afterCreate with
        forest := concatSiblings (updatePropsIndexed newIdx (trim old.forest new.forest))
          (ofLeafList (freshLabels old.forest new.forest)) } := by
  have hkept : ∀ a ∈ new.forest.labels, ∀ prior, old.forest.propsOf a.1 = some prior →
      afterCreate.forest.propsOf a.1 = some prior ∧ propsKind prior = propsKind a.2 := by
    intro a ha prior hp
    refine ⟨?_, hKinds a ha prior hp⟩
    have hpriorMem := HostForest.mem_of_propsOf_eq_some old.forest a.1 prior hp
    have holdMem : a.1 ∈ old.forest.ids := List.mem_map.mpr ⟨(a.1, prior), hpriorMem, rfl⟩
    have hnewMem : a.1 ∈ new.forest.ids := List.mem_map.mpr ⟨a, ha, rfl⟩
    have hnewCont : new.forest.contains a.1 = true := by simpa [HostForest.contains] using hnewMem
    have htrimIds := ids_trim_eq_filter old.forest new.forest hKeptClosed
    have haTrimId : a.1 ∈ (trim old.forest new.forest).ids := by
      rw [htrimIds]
      exact List.mem_filter.mpr ⟨holdMem, hnewCont⟩
    obtain ⟨b, hbTrim, hbid⟩ := List.mem_map.mp haTrimId
    rcases b with ⟨bid, bp⟩
    dsimp at hbid
    subst bid
    have hbOld : (a.1, bp) ∈ old.forest.labels := mem_labels_trim old.forest new.forest (a.1, bp) hbTrim
    have hbpEq : old.forest.propsOf a.1 = some bp := HostForest.propsOf_of_mem old.forest a.1 bp hOldValid.2.1 hbOld
    rw [hp] at hbpEq
    cases hbpEq
    have hInAfter : (a.1, prior) ∈ afterCreate.forest.labels := by
      rw [hForest, labels_appendLabels]
      exact List.mem_append_left _ hbTrim
    exact HostForest.propsOf_of_mem afterCreate.forest a.1 prior hvAfter.2.1 hInAfter
  have hfresh : ∀ a ∈ new.forest.labels, old.forest.propsOf a.1 = none →
      afterCreate.forest.propsOf a.1 = some a.2 := by
    intro a ha hp
    have hnotOld := HostForest.contains_false_of_propsOf_none old.forest a.1 hOldValid.2.1 hp
    have haFresh : a ∈ freshLabels old.forest new.forest :=
      List.mem_filter.mpr ⟨ha, by simp [hnotOld]⟩
    have hInAfter : a ∈ afterCreate.forest.labels := by
      rw [hForest, labels_appendLabels]
      exact List.mem_append_right _ haFresh
    exact HostForest.propsOf_of_mem afterCreate.forest a.1 a.2 hvAfter.2.1 hInAfter
  obtain ⟨done, hdone, hdoneLabels, hdoneFrame⟩ :=
    setKeptLabels_success semantic physical old.forest new.forest.labels afterCreate
      hvAfter hNewNodup hkept hfresh
  have hsetters : ∀ op ∈ setKept semantic physical old.forest new.forest, IsSetter op :=
    fun op hop => setKeptLabels_setters semantic physical old.forest new.forest.labels op (by simpa [setKept] using hop)
  have hframe := runBatch_setters_frame afterCreate done
    (setKept semantic physical old.forest new.forest) hsetters (by simpa [setKept] using hdone)
  have hvDone := runBatch_valid afterCreate done _ hvAfter (by simpa [setKept] using hdone)
  have hIdsIff : ∀ id, id ∈ afterCreate.forest.ids ↔ id ∈ new.forest.ids := by
    intro id
    have htrimIds := ids_trim_eq_filter old.forest new.forest hKeptClosed
    simp only [HostForest.ids, hForest, labels_appendLabels, List.map_append, List.mem_append]
    change id ∈ (trim old.forest new.forest).ids ∨ id ∈ (freshLabels old.forest new.forest).map Prod.fst ↔
      id ∈ new.forest.ids
    rw [htrimIds]
    constructor
    · intro h
      rcases h with h1 | h2
      · have hc := (List.mem_filter.mp h1).2
        simpa [HostForest.contains] using hc
      · obtain ⟨a, ha, hid⟩ := List.mem_map.mp h2
        have hmem := (List.mem_filter.mp ha).1
        exact List.mem_map.mpr ⟨a, hmem, hid⟩
    · intro h
      by_cases hold : old.forest.contains id = true
      · left
        exact List.mem_filter.mpr ⟨by simpa [HostForest.contains] using hold,
          by simpa [HostForest.contains] using h⟩
      · right
        have hfalse : old.forest.contains id = false := by cases hc : old.forest.contains id <;> simp_all
        obtain ⟨a, ha, hid⟩ := List.mem_map.mp h
        refine List.mem_map.mpr ⟨a, ?_, hid⟩
        exact List.mem_filter.mpr ⟨ha, by simp [hid, hfalse]⟩
  let fastForest := updatePropsIndexed newIdx afterCreate.forest
  have hFastNodup : fastForest.ids.Nodup := by
    rw [ids_updatePropsIndexed]
    exact hvAfter.2.1
  have hPropsEq : ∀ id, done.forest.propsOf id = fastForest.propsOf id := by
    intro id
    by_cases hid : id ∈ new.forest.ids
    · obtain ⟨a, ha, rfl⟩ := List.mem_map.mp hid
      have hDoneP := hdoneLabels a ha
      have hNewP : new.forest.propsOf a.1 = some a.2 :=
        HostForest.propsOf_of_mem new.forest a.1 a.2 hNewNodup ha
      have hAfterId : a.1 ∈ afterCreate.forest.ids := (hIdsIff a.1).mpr hid
      have hAfterCont : afterCreate.forest.contains a.1 = true := by
        simpa [HostForest.contains] using hAfterId
      cases hap : afterCreate.forest.propsOf a.1 with
      | none =>
        have hcf := HostForest.contains_false_of_propsOf_none afterCreate.forest a.1 hvAfter.2.1 hap
        simp [hAfterCont] at hcf
      | some oldP =>
        rw [hDoneP]
        dsimp [fastForest]
        rw [propsOf_updatePropsIndexed, hap, hNewIdx a.1, hNewP]
        rfl
    · have hNotAfter : id ∉ afterCreate.forest.ids := fun h => hid ((hIdsIff id).mp h)
      have hAfterCont : afterCreate.forest.contains id = false := by
        simpa [HostForest.contains] using hNotAfter
      have hAfterNone : afterCreate.forest.propsOf id = none :=
        HostForest.propsOf_none_of_contains_false afterCreate.forest id hAfterCont
      have hDoneP := hdoneFrame id (by simpa [HostForest.ids] using hid)
      rw [hDoneP, hAfterNone]
      dsimp [fastForest]
      rw [propsOf_updatePropsIndexed, hAfterNone]
      rfl
  have hForestEq : done.forest = fastForest :=
    HostForest.ext_of_observations done.forest fastForest hvDone.2.1 hFastNodup
      (hframe.2.2.2.2.1.trans (rootIds_updatePropsIndexed newIdx afterCreate.forest).symm)
      (fun id => (hframe.2.2.2.2.2 id).trans (kidsOf_updatePropsIndexed newIdx afterCreate.forest id).symm)
      hPropsEq
  have hFastRewrite : fastForest =
      concatSiblings (updatePropsIndexed newIdx (trim old.forest new.forest))
        (ofLeafList (freshLabels old.forest new.forest)) := by
    dsimp [fastForest]
    rw [hForest, ← concatSiblings_ofLeafList, updatePropsIndexed_concatSiblings]
    congr 1
    apply updatePropsIndexed_ofLeafList_eq_self
    intro a ha
    have haNew := (List.mem_filter.mp ha).1
    rw [hNewIdx a.1]
    exact HostForest.propsOf_of_mem new.forest a.1 a.2 hNewNodup haNew
  have hStateEq : done = { afterCreate with
      forest := concatSiblings (updatePropsIndexed newIdx (trim old.forest new.forest))
        (ofLeafList (freshLabels old.forest new.forest)) } := by
    cases done
    cases afterCreate
    simp only [HState.mk.injEq] at *
    exact ⟨hframe.1, hframe.2.1, hframe.2.2.1, hForestEq.trans hFastRewrite⟩
  simpa [setKept, hStateEq] using hdone

theorem emitFastCore_spec (semantic physical : HostForest) (old new : HState) :
    (emitFastCore semantic physical old new).1 =
      initialReference semantic physical old.forest new.forest ∧
    (emitFastCore semantic physical old new).2 =
      runBatch old (initialReference semantic physical old.forest new.forest) := by
  unfold emitFastCore
  dsimp only
  by_cases hNoop :
      (forestEq old.forest new.forest && forestEq semantic old.forest &&
        forestEq physical old.forest &&
        ((indexForestCount old.forest).idx.size == (indexForestCount old.forest).count)) = true
  · rw [ite_eq_left hNoop]
    simp only [Bool.and_eq_true, beq_iff_eq] at hNoop
    rcases hNoop with ⟨⟨⟨hON, hSO⟩, hPO⟩, hSz⟩
    have hEqON : old.forest = new.forest := (forestEq_eq_true_iff _ _).mp hON
    have hEqSO : semantic = old.forest := (forestEq_eq_true_iff _ _).mp hSO
    have hEqPO : physical = old.forest := (forestEq_eq_true_iff _ _).mp hPO
    have hNodup : old.forest.ids.Nodup := nodup_of_indexForestCount_size_eq old.forest hSz
    have hInitNil : initialReference semantic physical old.forest new.forest = [] := by
      rw [← hEqON, hEqSO, hEqPO]
      simp [initialReference, removeAbsent_self, createFresh_self, setKept_self_of_nodup old.forest hNodup]
    simp [hInitNil]
  · rw [ite_eq_right hNoop]
    -- Index properties shared across all branches
    have hOldGet : ∀ id, (indexForestCount old.forest).idx[id.serial]? = old.forest.propsOf id := by
      intro id; rw [indexForestCount_idx, indexForest_getElem?]
    have hOldCont : ∀ id, (indexForestCount old.forest).idx.contains id.serial = old.forest.contains id := by
      intro id; rw [indexForestCount_idx, indexForest_contains]
    -- Unpack (newIdx, newNoDup, newLabels)
    let newTriple :=
      if forestEq old.forest new.forest then
        ((indexForestCount old.forest).idx,
          (indexForestCount old.forest).idx.size == (indexForestCount old.forest).count,
          labelsFast old.forest)
      else
        let nr := indexAndLabels new.forest
        (nr.idx, nr.idx.size == nr.count, nr.labelsRev.reverse)
    have hNewGet : ∀ id, newTriple.1[id.serial]? = new.forest.propsOf id := by
      intro id
      dsimp only [newTriple]
      split
      · rename_i hEq
        have he := (forestEq_eq_true_iff _ _).mp hEq
        rw [← he, hOldGet]
      · simp [indexAndLabels_idx, indexForest_getElem?]
    have hNewCont : ∀ id, newTriple.1.contains id.serial = new.forest.contains id := by
      intro id
      dsimp only [newTriple]
      split
      · rename_i hEq
        have he := (forestEq_eq_true_iff _ _).mp hEq
        rw [← he, hOldCont]
      · simp [indexAndLabels_idx, indexForest_contains]
    have hNewNodupOf : newTriple.2.1 = true → new.forest.ids.Nodup := by
      intro hnd
      dsimp only [newTriple] at hnd
      split at hnd
      · rename_i hEq
        have he := (forestEq_eq_true_iff _ _).mp hEq
        rw [← he]
        exact nodup_of_indexForestCount_size_eq old.forest (beq_iff_eq.mp hnd)
      · exact nodup_of_indexAndLabels_size_eq new.forest (beq_iff_eq.mp hnd)
    have hNewLabels : newTriple.2.2 = Forest.labels new.forest := by
      dsimp only [newTriple]
      split
      · rename_i hEq
        have he := (forestEq_eq_true_iff _ _).mp hEq
        rw [← he, labelsFast_eq]
      · exact indexAndLabels_labels new.forest
    let semIdx :=
      if forestEq semantic old.forest then (indexForestCount old.forest).idx
      else if forestEq semantic new.forest then newTriple.1
      else indexForest semantic
    have hSemGet : ∀ id, semIdx[id.serial]? = semantic.propsOf id := by
      intro id
      dsimp only [semIdx]
      split
      · rename_i hEq
        have he := (forestEq_eq_true_iff _ _).mp hEq
        rw [he, hOldGet]
      · split
        · rename_i hEq
          have he := (forestEq_eq_true_iff _ _).mp hEq
          rw [he, hNewGet]
        · exact indexForest_getElem? semantic id
    let physIdx :=
      if forestEq physical old.forest then (indexForestCount old.forest).idx
      else if forestEq physical new.forest then newTriple.1
      else if forestEq physical semantic then semIdx
      else indexForest physical
    have hPhysGet : ∀ id, physIdx[id.serial]? = physical.propsOf id := by
      intro id
      dsimp only [physIdx]
      split
      · rename_i hEq
        have he := (forestEq_eq_true_iff _ _).mp hEq
        rw [he, hOldGet]
      · split
        · rename_i hEq
          have he := (forestEq_eq_true_iff _ _).mp hEq
          rw [he, hNewGet]
        · split
          · rename_i hEq
            have he := (forestEq_eq_true_iff _ _).mp hEq
            rw [he, hSemGet]
          · exact indexForest_getElem? physical id
    have hRemEq :
        (if forestEq old.forest new.forest then [] else removeAbsentRev newTriple.1 old.forest []).reverse =
          removeAbsent old.forest new.forest := by
      split
      · rename_i hEq
        have he := (forestEq_eq_true_iff _ _).mp hEq
        rw [he, removeAbsent_self]
        rfl
      · rw [removeAbsentRev_eq newTriple.1 old.forest new.forest [] hNewCont]
        simp
    have hFreshEq :
        (if forestEq old.forest new.forest then [] else freshLabelsRev (indexForestCount old.forest).idx newTriple.2.2 []).reverse =
          freshLabels old.forest new.forest := by
      split
      · rename_i hEq
        have he := (forestEq_eq_true_iff _ _).mp hEq
        rw [he, freshLabels_self]
        rfl
      · rw [hNewLabels, freshLabelsRev_eq (indexForestCount old.forest).idx old.forest hOldCont]
        simp [freshLabels]
    have hCreEq :
        ((if forestEq old.forest new.forest then [] else freshLabelsRev (indexForestCount old.forest).idx newTriple.2.2 []).reverse.map
          (fun a => Host.Op.create a.1 a.2)) = createFresh old.forest new.forest := by
      rw [hFreshEq]
      rfl
    have hSetSpec := setKeptCheckedRev_spec semIdx physIdx (indexForestCount old.forest).idx
      semantic physical old.forest
      (forestEq semantic old.forest) (forestEq physical old.forest)
      hSemGet hPhysGet hOldGet
      (fun h => (forestEq_eq_true_iff _ _).mp h)
      (fun h => (forestEq_eq_true_iff _ _).mp h)
      newTriple.2.2 [] true
    have hSetEq :
        (setKeptCheckedRev semIdx physIdx (indexForestCount old.forest).idx
          (forestEq semantic old.forest) (forestEq physical old.forest) newTriple.2.2 [] true).1.reverse =
          setKept semantic physical old.forest new.forest := by
      rw [hSetSpec.1, hNewLabels]
      simp [setKept]
    have hInitEq :
        (let remOps := (if forestEq old.forest new.forest then [] else removeAbsentRev newTriple.1 old.forest []).reverse
         let creOps := (if forestEq old.forest new.forest then [] else freshLabelsRev (indexForestCount old.forest).idx newTriple.2.2 []).reverse.map
           (fun a => Host.Op.create a.1 a.2)
         let setOps := (setKeptCheckedRev semIdx physIdx (indexForestCount old.forest).idx
           (forestEq semantic old.forest) (forestEq physical old.forest) newTriple.2.2 [] true).1.reverse
         let remCreOps := if creOps.isEmpty then remOps else if remOps.isEmpty then creOps else remOps ++ creOps
         if setOps.isEmpty then remCreOps else if remCreOps.isEmpty then setOps else remCreOps ++ setOps) =
        initialReference semantic physical old.forest new.forest := by
      dsimp only
      rw [append_opt_eq, append_opt_eq, hRemEq, hCreEq, hSetEq]
      rfl
    refine ⟨hInitEq, ?_⟩
    -- Prove second component equals `runBatch old (initialReference ...)`
    dsimp only
    -- Rewrite initial ops inside the `afterBase` expression using `hInitEq`, `hRemEq`, `hFreshEq`, `hSetEq`
    change (let remOps := (if forestEq old.forest new.forest then [] else removeAbsentRev newTriple.1 old.forest []).reverse
      let fresh := (if forestEq old.forest new.forest then [] else freshLabelsRev (indexForestCount old.forest).idx newTriple.2.2 []).reverse
      let creOps := fresh.map (fun a => Host.Op.create a.1 a.2)
      let setRes := setKeptCheckedRev semIdx physIdx (indexForestCount old.forest).idx
        (forestEq semantic old.forest) (forestEq physical old.forest) newTriple.2.2 [] true
      let setOps := setRes.1.reverse
      let remCreOps := if creOps.isEmpty then remOps else if remOps.isEmpty then creOps else remOps ++ creOps
      let initial := if setOps.isEmpty then remCreOps else if remCreOps.isEmpty then setOps else remCreOps ++ setOps
      if initial.isEmpty then .ok old
      else if ((indexForestCount old.forest).idx.size == (indexForestCount old.forest).count) &&
          decide (old.nextId ≤ old.capacity) && checkSerialsAndLegal old.nextId old.forest then
        let (trimmed, keptClosed) :=
          if remOps.isEmpty then (old.forest, true)
          else trimCheckedIndexed newTriple.1 old.forest
        if decide (old.nextId + fresh.length ≤ old.capacity) && checkSerialRange fresh old.nextId then
          let afterCreate : HState :=
            { old with
              nextId := old.nextId + fresh.length
              forest := if fresh.isEmpty then trimmed else concatSiblings trimmed (ofLeafList fresh) }
          if setOps.isEmpty then .ok afterCreate
          else if setOps.length > 4 && newTriple.2.1 && keptClosed && setRes.2 then
            let updatedTrimmed := updatePropsIndexed newTriple.1 trimmed
            let finalForest :=
              if fresh.isEmpty then updatedTrimmed
              else concatSiblings updatedTrimmed (ofLeafList fresh)
            .ok { afterCreate with forest := finalForest }
          else runBatch afterCreate setOps
        else runBatch old initial
      else runBatch old initial) =
      runBatch old (initialReference semantic physical old.forest new.forest)
    dsimp only
    rw [hInitEq]
    by_cases hEmpty : (initialReference semantic physical old.forest new.forest).isEmpty = true
    · rw [ite_eq_left hEmpty]
      have hNil : initialReference semantic physical old.forest new.forest = [] := List.isEmpty_iff.mp hEmpty
      simp [hNil]
    · rw [ite_eq_right hEmpty]
      by_cases hOldOk :
          (((indexForestCount old.forest).idx.size == (indexForestCount old.forest).count) &&
            decide (old.nextId ≤ old.capacity) && checkSerialsAndLegal old.nextId old.forest) = true
      · rw [ite_eq_left hOldOk]
        simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at hOldOk
        rcases hOldOk with ⟨⟨hOldSz, hOldCap⟩, hOldCheck⟩
        have hOldValid : HValid old :=
          hvalid_of_checks old hOldCap (nodup_of_indexForestCount_size_eq old.forest hOldSz) hOldCheck
        have hTrimPair :
            (if (if forestEq old.forest new.forest then [] else removeAbsentRev newTriple.1 old.forest []).reverse.isEmpty
             then (old.forest, true) else trimCheckedIndexed newTriple.1 old.forest).1 =
            trim old.forest new.forest ∧
            ((if (if forestEq old.forest new.forest then [] else removeAbsentRev newTriple.1 old.forest []).reverse.isEmpty
              then (old.forest, true) else trimCheckedIndexed newTriple.1 old.forest).2 = true →
             HostForest.KeptClosed old.forest new.forest) := by
          rw [hRemEq]
          split
          · rename_i hRemNil
            have hNil := List.isEmpty_iff.mp hRemNil
            obtain ⟨ht, hc⟩ := trim_and_keptClosed_of_removeAbsent_nil old.forest new.forest hNil
            exact ⟨ht.symm, fun _ => hc⟩
          · exact ⟨trimCheckedIndexed_fst newTriple.1 old.forest new.forest hNewCont,
              trimCheckedIndexed_snd newTriple.1 old.forest new.forest hNewCont⟩
        rw [hFreshEq, hSetEq]
        by_cases hFreshOk :
            (decide (old.nextId + (freshLabels old.forest new.forest).length ≤ old.capacity) &&
              checkSerialRange (freshLabels old.forest new.forest) old.nextId) = true
        · rw [ite_eq_left hFreshOk]
          simp only [Bool.and_eq_true, decide_eq_true_eq] at hFreshOk
          rcases hFreshOk with ⟨hCapFresh, hSerFresh⟩
          have hSerials := checkSerialRange_sound (freshLabels old.forest new.forest) old.nextId hSerFresh
          have hRunRem : runBatch old (removeAbsent old.forest new.forest) =
              .ok { old with forest := trim old.forest new.forest } :=
            removeAbsent_batch_success old new hOldValid
          have hvRem : HValid { old with forest := trim old.forest new.forest } :=
            runBatch_valid old _ _ hOldValid hRunRem
          have hRunCre : runBatch { old with forest := trim old.forest new.forest }
              (createFresh old.forest new.forest) =
              .ok { old with
                nextId := old.nextId + (freshLabels old.forest new.forest).length
                forest := appendLabels (trim old.forest new.forest) (freshLabels old.forest new.forest) } :=
            runBatch_create_serials { old with forest := trim old.forest new.forest }
              (freshLabels old.forest new.forest) hvRem hCapFresh hSerials
          have hRunRemCre : runBatch old (removeAbsent old.forest new.forest ++ createFresh old.forest new.forest) =
              .ok { old with
                nextId := old.nextId + (freshLabels old.forest new.forest).length
                forest := appendLabels (trim old.forest new.forest) (freshLabels old.forest new.forest) } := by
            rw [runBatch_append, hRunRem]
            simpa [bind, Except.bind] using hRunCre
          have hForestAfterCreate :
              (if (freshLabels old.forest new.forest).isEmpty
               then (if (if forestEq old.forest new.forest then [] else removeAbsentRev newTriple.1 old.forest []).reverse.isEmpty
                     then (old.forest, true) else trimCheckedIndexed newTriple.1 old.forest).1
               else concatSiblings
                 (if (if forestEq old.forest new.forest then [] else removeAbsentRev newTriple.1 old.forest []).reverse.isEmpty
                  then (old.forest, true) else trimCheckedIndexed newTriple.1 old.forest).1
                 (ofLeafList (freshLabels old.forest new.forest))) =
              appendLabels (trim old.forest new.forest) (freshLabels old.forest new.forest) := by
            rw [hTrimPair.1]
            cases hf : freshLabels old.forest new.forest with
            | nil => simp [appendLabels]
            | cons a rest => simp [concatSiblings_ofLeafList]
          let afterCreate : HState :=
            { old with
              nextId := old.nextId + (freshLabels old.forest new.forest).length
              forest := appendLabels (trim old.forest new.forest) (freshLabels old.forest new.forest) }
          have hRunFull : runBatch old (initialReference semantic physical old.forest new.forest) =
              runBatch afterCreate (setKept semantic physical old.forest new.forest) := by
            unfold initialReference
            rw [runBatch_append, hRunRemCre]
            rfl
          rw [hForestAfterCreate, hRunFull]
          by_cases hSetEmpty : (setKept semantic physical old.forest new.forest).isEmpty = true
          · rw [ite_eq_left hSetEmpty]
            have hNil := List.isEmpty_iff.mp hSetEmpty
            simp [hNil, afterCreate]
          · rw [ite_eq_right hSetEmpty]
            by_cases hFastSet :
                (decide ((setKept semantic physical old.forest new.forest).length > 4) &&
                  newTriple.2.1 &&
                  (if (if forestEq old.forest new.forest then [] else removeAbsentRev newTriple.1 old.forest []).reverse.isEmpty
                   then (old.forest, true) else trimCheckedIndexed newTriple.1 old.forest).2 &&
                  (setKeptCheckedRev semIdx physIdx (indexForestCount old.forest).idx
                    (forestEq semantic old.forest) (forestEq physical old.forest) newTriple.2.2 [] true).2) = true
            · rw [ite_eq_left hFastSet]
              simp only [Bool.and_eq_true] at hFastSet
              rcases hFastSet with ⟨⟨⟨_, hNN⟩, hKC⟩, hKK⟩
              have hNewNodup : new.forest.ids.Nodup := hNewNodupOf hNN
              have hKeptClosed : HostForest.KeptClosed old.forest new.forest := hTrimPair.2 hKC
              have hKinds : ∀ a ∈ new.forest.labels, ∀ prior, old.forest.propsOf a.1 = some prior →
                  propsKind prior = propsKind a.2 := by
                have hkk := (hSetSpec.2 hKK).2
                simpa [hNewLabels] using hkk
              have hvAfter : HValid afterCreate :=
                runBatch_valid old afterCreate _ hOldValid hRunRemCre
              have hSetRun := fast_setKept_eq_updateProps semantic physical old new afterCreate newTriple.1
                hOldValid hNewNodup hKeptClosed hNewGet hvAfter rfl hKinds
              rw [hSetRun, hTrimPair.1]
              congr 1
              cases hf : freshLabels old.forest new.forest with
              | nil => simp [afterCreate, hf, ofLeafList, concatSiblings_nil]
              | cons a rest => simp [afterCreate, hf]
            · rw [ite_eq_right hFastSet]
        · rw [ite_eq_right hFreshOk]
      · rw [ite_eq_right hOldOk]

theorem emitFastCore_fst (semantic physical : HostForest) (old new : HState) :
    (emitFastCore semantic physical old new).1 =
      initialReference semantic physical old.forest new.forest :=
  (emitFastCore_spec semantic physical old new).1

theorem emitFastCore_snd (semantic physical : HostForest) (old new : HState) :
    (emitFastCore semantic physical old new).2 =
      runBatch old (initialReference semantic physical old.forest new.forest) :=
  (emitFastCore_spec semantic physical old new).2

theorem initialFast_eq (semantic physical old new : HostForest) :
    initialFast semantic physical old new = initialReference semantic physical old new := by
  unfold initialFast
  dsimp only
  by_cases hNoop :
      (forestEq old new && forestEq semantic old && forestEq physical old &&
        ((indexForestCount old).idx.size == (indexForestCount old).count)) = true
  · rw [ite_eq_left hNoop]
    simp only [Bool.and_eq_true, beq_iff_eq] at hNoop
    rcases hNoop with ⟨⟨⟨hON, hSO⟩, hPO⟩, hSz⟩
    have hEqON : old = new := (forestEq_eq_true_iff _ _).mp hON
    have hEqSO : semantic = old := (forestEq_eq_true_iff _ _).mp hSO
    have hEqPO : physical = old := (forestEq_eq_true_iff _ _).mp hPO
    have hNodup : old.ids.Nodup := nodup_of_indexForestCount_size_eq old hSz
    rw [← hEqON, hEqSO, hEqPO]
    simp [initialReference, removeAbsent_self, createFresh_self, setKept_self_of_nodup old hNodup]
  · rw [ite_eq_right hNoop]
    have hOldGet : ∀ id, (indexForestCount old).idx[id.serial]? = old.propsOf id := by
      intro id; rw [indexForestCount_idx, indexForest_getElem?]
    have hOldCont : ∀ id, (indexForestCount old).idx.contains id.serial = old.contains id := by
      intro id; rw [indexForestCount_idx, indexForest_contains]
    let newPair :=
      if forestEq old new then ((indexForestCount old).idx, labelsFast old)
      else let nr := indexAndLabels new; (nr.idx, nr.labelsRev.reverse)
    have hNewGet : ∀ id, newPair.1[id.serial]? = new.propsOf id := by
      intro id; dsimp only [newPair]; split
      · rename_i hEq; rw [← (forestEq_eq_true_iff _ _).mp hEq, hOldGet]
      · simp [indexAndLabels_idx, indexForest_getElem?]
    have hNewCont : ∀ id, newPair.1.contains id.serial = new.contains id := by
      intro id; dsimp only [newPair]; split
      · rename_i hEq; rw [← (forestEq_eq_true_iff _ _).mp hEq, hOldCont]
      · simp [indexAndLabels_idx, indexForest_contains]
    have hNewLabels : newPair.2 = Forest.labels new := by
      dsimp only [newPair]; split
      · rename_i hEq; rw [← (forestEq_eq_true_iff _ _).mp hEq, labelsFast_eq]
      · exact indexAndLabels_labels new
    let semIdx :=
      if forestEq semantic old then (indexForestCount old).idx
      else if forestEq semantic new then newPair.1
      else indexForest semantic
    have hSemGet : ∀ id, semIdx[id.serial]? = semantic.propsOf id := by
      intro id; dsimp only [semIdx]; split
      · rename_i hEq; rw [(forestEq_eq_true_iff _ _).mp hEq, hOldGet]
      · split
        · rename_i hEq; rw [(forestEq_eq_true_iff _ _).mp hEq, hNewGet]
        · exact indexForest_getElem? semantic id
    let physIdx :=
      if forestEq physical old then (indexForestCount old).idx
      else if forestEq physical new then newPair.1
      else if forestEq physical semantic then semIdx
      else indexForest physical
    have hPhysGet : ∀ id, physIdx[id.serial]? = physical.propsOf id := by
      intro id; dsimp only [physIdx]; split
      · rename_i hEq; rw [(forestEq_eq_true_iff _ _).mp hEq, hOldGet]
      · split
        · rename_i hEq; rw [(forestEq_eq_true_iff _ _).mp hEq, hNewGet]
        · split
          · rename_i hEq; rw [(forestEq_eq_true_iff _ _).mp hEq, hSemGet]
          · exact indexForest_getElem? physical id
    have hRemEq :
        (if forestEq old new then [] else (removeAbsentRev newPair.1 old []).reverse) =
          removeAbsent old new := by
      split
      · rename_i hEq; rw [(forestEq_eq_true_iff _ _).mp hEq, removeAbsent_self]
      · rw [removeAbsentRev_eq newPair.1 old new [] hNewCont]; simp
    have hCreEq :
        (if forestEq old new then [] else (createFreshRev (indexForestCount old).idx newPair.2 []).reverse) =
          createFresh old new := by
      split
      · rename_i hEq; rw [(forestEq_eq_true_iff _ _).mp hEq, createFresh_self]
      · rw [hNewLabels, createFreshRev_eq (indexForestCount old).idx old hOldCont]; simp [createFresh]
    have hSetSpec := setKeptCheckedRev_spec semIdx physIdx (indexForestCount old).idx
      semantic physical old (forestEq semantic old) (forestEq physical old)
      hSemGet hPhysGet hOldGet
      (fun h => (forestEq_eq_true_iff _ _).mp h)
      (fun h => (forestEq_eq_true_iff _ _).mp h)
      newPair.2 [] true
    have hSetEq :
        (setKeptCheckedRev semIdx physIdx (indexForestCount old).idx
          (forestEq semantic old) (forestEq physical old) newPair.2 [] true).1.reverse =
          setKept semantic physical old new := by
      rw [hSetSpec.1, hNewLabels]; simp [setKept]
    rw [append_opt_eq, append_opt_eq, hRemEq, hCreEq, hSetEq]
    rfl

/-- Reference complete diff emitter using left-to-right placement (oracle/fallback reference). -/
def emitReference (semantic : HostForest) (physical : HostForest) (old new : HState) :
    Except Host.HostErr (List Host.Op) := do
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest
  let afterBase ← runBatch old initial
  let (_, placeOps) ← placeReference afterBase new
  pure (initial ++ placeOps)

def emit (semantic : HostForest) (physical : HostForest) (old new : HState) :
    Except Host.HostErr (List Host.Op) := do
  let (initial, baseRes) := emitFastCore semantic physical old new
  let afterBase ← baseRes
  let (_, placeOps) ← placeFast afterBase new
  pure (initial ++ placeOps)

theorem emit_eq_unoptimized (semantic : HostForest) (physical : HostForest) (old new : HState) :
    emit semantic physical old new =
      (do
        let initial := removeAbsent old.forest new.forest ++
          createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest
        let afterBase ← runBatch old initial
        let (_, placeOps) ← placeFast afterBase new
        pure (initial ++ placeOps)) := by
  unfold emit
  have hfst := emitFastCore_fst semantic physical old new
  have hsnd := emitFastCore_snd semantic physical old new
  cases hc : emitFastCore semantic physical old new with
  | mk initial baseRes =>
    rw [hc] at hfst hsnd
    dsimp only at hfst hsnd ⊢
    rw [hfst, hsnd]
    rfl

theorem emit_trace (semantic : HostForest) (physical : HostForest) (old new : HState) (ops : List Host.Op)
    (h : emit semantic physical old new = .ok ops) :
    ∃ done, runBatch old ops = .ok done := by
  rw [emit_eq_unoptimized] at h
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest
  cases hb : runBatch old initial with
  | error e =>
    dsimp [initial] at hb
    dsimp at h
    rw [hb] at h
    simp [bind, Except.bind] at h
  | ok base =>
    dsimp [initial] at hb
    dsimp at h
    rw [hb] at h
    cases hp : placeFast base new with
    | error e => simp [hp, bind, Except.bind] at h
    | ok pair =>
      obtain ⟨done, placeOps⟩ := pair
      simp [hp, bind, Except.bind, Except.pure, pure, Pure.pure] at h
      subst ops
      refine ⟨done, ?_⟩
      have hplace := placeFast_trace base new done placeOps hp
      have hbatch : runBatch old (initial ++ placeOps) = .ok done := by
        rw [runBatch_append, hb]
        simpa [Except.bind] using hplace
      simpa [initial, List.append_assoc] using hbatch


theorem compatible_emitReference_correct (semantic : HostForest) (physical : HostForest)
    (old new : HState) (hc : Compatible old new) :
    ∃ ops, emitReference semantic physical old new = .ok ops ∧ runBatch old ops = .ok new := by
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest
  obtain ⟨base, hbase, _, _, _, _, _, _, _⟩ :=
    compatible_base_setters_success semantic physical old new hc
  have hinv : PlacementInvariant base new :=
    compatible_base_invariant semantic physical old new base hc hbase
  obtain ⟨placeOps, hplace⟩ := placeReference_success base new hc.2.1 hinv
  refine ⟨initial ++ placeOps, ?_, ?_⟩
  · unfold emitReference
    dsimp
    rw [hbase]
    simp [hplace, bind, Except.bind, Except.pure, pure, Pure.pure, initial]
  · have hpBatch := placeReference_trace base new new placeOps hplace
    rw [runBatch_append, hbase]
    simpa [Except.bind] using hpBatch


theorem compatible_emit_correct (semantic : HostForest) (physical : HostForest) (old new : HState)
    (hc : Compatible old new) :
    ∃ ops, emit semantic physical old new = .ok ops ∧ runBatch old ops = .ok new := by
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest
  obtain ⟨base, hbase, _, _, _, _, _, _, _⟩ :=
    compatible_base_setters_success semantic physical old new hc
  have hinv : PlacementInvariant base new :=
    compatible_base_invariant semantic physical old new base hc hbase
  obtain ⟨placeOps, hplace, hpBatch, _⟩ := placeFast_success base new hc.2.1 hinv
  refine ⟨initial ++ placeOps, ?_, ?_⟩
  · rw [emit_eq_unoptimized]
    dsimp
    rw [hbase]
    simp [hplace, bind, Except.bind, Except.pure, pure, Pure.pure, initial]
  · rw [runBatch_append, hbase]
    simpa [Except.bind] using hpBatch


theorem compatible_emit_actual_correct (physical : HostForest) (actual modeled target : HState)
    (ha : Compatible actual target) (hm : Compatible modeled target)
    (hs : skeleton actual.forest = skeleton modeled.forest)
    (hr : ∀ id prior, modeled.forest.propsOf id = some prior →
      ∃ full, actual.forest.propsOf id = some full ∧ SemanticBaseline full prior) :
    ∃ ops, emit actual.forest physical modeled target = .ok ops ∧
      runBatch actual ops = .ok target := by
  obtain ⟨base, hb, hab⟩ := actual_base_convergence physical actual modeled target ha hm hs hr
  have hinv := compatible_base_invariant actual.forest physical modeled target base hm hb
  obtain ⟨placeOps, hplace, hpBatch, _⟩ := placeFast_success base target hm.2.1 hinv
  let initial := removeAbsent modeled.forest target.forest ++
    createFresh modeled.forest target.forest ++ setKept actual.forest physical modeled.forest target.forest
  refine ⟨initial ++ placeOps, ?_, ?_⟩
  · rw [emit_eq_unoptimized]
    dsimp
    rw [hb]
    simp [hplace, bind, Except.bind, Except.pure, pure, Pure.pure, initial]
  · rw [runBatch_append, hab]
    simpa [Except.bind] using hpBatch

theorem emit_success_valid (semantic : HostForest) (physical : HostForest) (old new : HState) (ops : List Host.Op)
    (hv : HValid old) (h : emit semantic physical old new = .ok ops) :
    ∃ done, runBatch old ops = .ok done ∧ HValid done := by
  obtain ⟨done, hbatch⟩ := emit_trace semantic physical old new ops h
  exact ⟨done, hbatch, runBatch_valid old done ops hv hbatch⟩


def expectedWrites (semantic : HostForest) (physical old new : HostForest) : List (NodeId × String) :=
  new.labels.flatMap fun (id, after) => match old.propsOf id with
    | none => []
    | some before => match before, after with
      | .element _, .element full => match full.input? with
        | none => []
        | some input => if propsInputValue? before == (physical.propsOf id).bind propsInputValue?
            then [] else [(id, input.value)]
      | _, _ => []

theorem propsDiff_writes (semantic : HostForest) (physical : HostForest) (id : NodeId) (before after : Props) :
    (propsDiff semantic physical id before after).flatMap physicalWrites =
      match before, after with
      | .element _, .element full => match full.input? with
        | none => []
        | some input => if propsInputValue? before == (physical.propsOf id).bind propsInputValue?
            then [] else [(id, input.value)]
      | _, _ => [] := by
  cases before <;> cases after <;> simp only [propsDiff]
  all_goals try exact elementUpdate_writes id _ _ _ _ _
  all_goals simp [Renderer.propsDiff, physicalWrites, List.flatMap_append]
  all_goals split <;> simp_all [physicalWrites]
  all_goals split <;> simp_all [physicalWrites]

theorem setKept_writes (semantic : HostForest) (physical old new : HostForest) :
    (setKept semantic physical old new).flatMap physicalWrites = expectedWrites semantic physical old new := by
  simp only [setKept, setKeptLabels, expectedWrites, List.flatMap_assoc]
  apply congrArg (fun f => new.labels.flatMap f)
  funext pair
  obtain ⟨id, props⟩ := pair
  cases h : old.propsOf id <;> simp only [h, List.flatMap_nil]
  exact propsDiff_writes semantic physical id _ _

private theorem places_no_writes (ops : List Op) (h : ∀ op ∈ ops, IsPlace op) :
    ops.flatMap physicalWrites = [] := by
  induction ops with
  | nil => rfl
  | cons op rest ih =>
    have ho := h op (by simp)
    cases op <;> simp_all [IsPlace, physicalWrites]

private theorem flatMap_empty (xs : List α) : xs.flatMap (fun _ => ([] : List β)) = [] := by
  induction xs <;> simp_all

/-- Exact ordered setter footprint, including both input representations. -/
theorem emit_writes (semantic : HostForest) (physical : HostForest) (old new : HState) (ops : List Op)
    (h : emit semantic physical old new = .ok ops) :
    ops.flatMap physicalWrites = expectedWrites semantic physical old.forest new.forest := by
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest
  cases hb : runBatch old initial with
  | error error =>
    dsimp [initial] at hb
    rw [emit_eq_unoptimized] at h
    dsimp at h
    rw [hb] at h
    simp only [bind, Except.bind] at h
    cases h
  | ok base =>
    dsimp [initial] at hb
    rw [emit_eq_unoptimized] at h
    dsimp at h
    rw [hb] at h
    simp only [bind, Except.bind] at h
    cases hp : placeFast base new with
    | error error => simp [hp] at h
    | ok pair =>
      obtain ⟨done, placeOps⟩ := pair
      simp [hp, bind, Except.bind, Except.pure, pure, Pure.pure] at h
      subst ops
      have hplace := places_no_writes placeOps
        (placeFast_only_places base new done placeOps hp)
      simp only [List.flatMap_append, hplace, List.append_nil,
        removeAbsent_eq_map, createFresh, List.flatMap_map]
      simp [physicalWrites, setKept_writes, flatMap_empty]

theorem emitReference_writes (semantic : HostForest) (physical : HostForest) (old new : HState) (ops : List Op)
    (h : emitReference semantic physical old new = .ok ops) :
    ops.flatMap physicalWrites = expectedWrites semantic physical old.forest new.forest := by
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest
  cases hb : runBatch old initial with
  | error error =>
    dsimp [initial] at hb
    unfold emitReference at h
    dsimp at h
    rw [hb] at h
    simp only [bind, Except.bind] at h
    cases h
  | ok base =>
    dsimp [initial] at hb
    unfold emitReference at h
    dsimp at h
    rw [hb] at h
    simp only [bind, Except.bind] at h
    cases hp : placeReference base new with
    | error error => simp [hp] at h
    | ok pair =>
      obtain ⟨done, placeOps⟩ := pair
      simp [hp, bind, Except.bind, Except.pure, pure, Pure.pure] at h
      subst ops
      have hplace := places_no_writes placeOps
        (placeReference_only_places base new done placeOps hp)
      simp only [List.flatMap_append, hplace, List.append_nil,
        removeAbsent_eq_map, createFresh, List.flatMap_map]
      simp [physicalWrites, setKept_writes, flatMap_empty]

theorem expectedWrites_no_id (semantic : HostForest) (physical old new : HostForest) (id : NodeId)
    (hsame : (old.propsOf id).bind propsInputValue? = (physical.propsOf id).bind propsInputValue?)
    (hunique : new.ids.Nodup)
    (value : String) :
    (id, value) ∉ expectedWrites semantic physical old new := by
  intro h
  unfold expectedWrites at h
  obtain ⟨⟨key, after⟩, hlabel, hop⟩ := List.mem_flatMap.mp h
  cases hp : old.propsOf key with
  | none => simp [hp] at hop
  | some before =>
    simp only [hp] at hop
    by_cases hid : key = id
    · subst key
      have ht := HostForest.propsOf_of_mem new id after hunique hlabel
      cases before <;> cases after <;> simp only at hop <;> try cases hop
      · rename_i a b
        have heq : propsInputValue? (.element a) = (physical.propsOf id).bind propsInputValue? := by
          simpa [hp] using hsame
        cases hi : b.input? <;> simp [hi, heq] at hop
    · cases before <;> cases after <;> simp only at hop <;> try cases hop
      · rename_i a b
        cases hi : b.input? <;> simp only [hi] at hop
        · cases hop
        · split at hop <;> simp_all

private theorem places_no_initializations (ops : List Op) (h : ∀ op ∈ ops, IsPlace op) :
    ops.flatMap physicalInitializations = [] := by
  induction ops with
  | nil => rfl
  | cons op rest ih =>
    have ho := h op (by simp)
    cases op <;> simp_all [IsPlace, physicalInitializations]

theorem setKept_initializations (semantic : HostForest) (physical old new : HostForest) :
    (setKept semantic physical old new).flatMap physicalInitializations = [] := by
  apply List.flatMap_eq_nil_iff.mpr
  intro op hop
  have hs := setKeptLabels_setters semantic physical old new.labels op hop
  cases op <;> simp_all [IsSetter, physicalInitializations]

theorem emit_initializations (semantic : HostForest) (physical : HostForest) (old new : HState) (ops : List Op)
    (h : emit semantic physical old new = .ok ops) :
    ops.flatMap physicalInitializations = (createFresh old.forest new.forest).flatMap physicalInitializations := by
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest
  cases hb : runBatch old initial with
  | error error =>
    dsimp [initial] at hb
    rw [emit_eq_unoptimized] at h
    dsimp at h
    rw [hb] at h
    simp only [bind, Except.bind] at h
    cases h
  | ok base =>
    dsimp [initial] at hb
    rw [emit_eq_unoptimized] at h
    dsimp at h
    rw [hb] at h
    simp only [bind, Except.bind] at h
    cases hp : placeFast base new with
    | error error => simp [hp] at h
    | ok pair =>
      obtain ⟨done, placeOps⟩ := pair
      simp [hp, bind, Except.bind, Except.pure, pure, Pure.pure] at h
      subst ops
      have hplace := places_no_initializations placeOps
        (placeFast_only_places base new done placeOps hp)
      simp only [List.flatMap_append, hplace, List.append_nil,
        removeAbsent_eq_map, createFresh, List.flatMap_map]
      simp [physicalInitializations, setKept_initializations, flatMap_empty]

theorem emitReference_initializations (semantic : HostForest) (physical : HostForest) (old new : HState) (ops : List Op)
    (h : emitReference semantic physical old new = .ok ops) :
    ops.flatMap physicalInitializations = (createFresh old.forest new.forest).flatMap physicalInitializations := by
  let initial := removeAbsent old.forest new.forest ++
    createFresh old.forest new.forest ++ setKept semantic physical old.forest new.forest
  cases hb : runBatch old initial with
  | error error =>
    dsimp [initial] at hb
    unfold emitReference at h
    dsimp at h
    rw [hb] at h
    simp only [bind, Except.bind] at h
    cases h
  | ok base =>
    dsimp [initial] at hb
    unfold emitReference at h
    dsimp at h
    rw [hb] at h
    simp only [bind, Except.bind] at h
    cases hp : placeReference base new with
    | error error => simp [hp] at h
    | ok pair =>
      obtain ⟨done, placeOps⟩ := pair
      simp [hp, bind, Except.bind, Except.pure, pure, Pure.pure] at h
      subst ops
      have hplace := places_no_initializations placeOps
        (placeReference_only_places base new done placeOps hp)
      simp only [List.flatMap_append, hplace, List.append_nil,
        removeAbsent_eq_map, createFresh, List.flatMap_map]
      simp [physicalInitializations, setKept_initializations, flatMap_empty]

/-- Observational refinement between active `Complete.emit` and `Complete.emitReference`:
    on every `Compatible` transition, both succeed, reach the exact same target `HState`,
    and produce identical ordered `physicalWrites` and `physicalInitializations`. -/
theorem emit_refines_reference (semantic : HostForest) (physical : HostForest)
    (old new : HState) (hc : Compatible old new) :
    ∃ optOps refOps,
      emit semantic physical old new = .ok optOps ∧
      emitReference semantic physical old new = .ok refOps ∧
      runBatch old optOps = .ok new ∧
      runBatch old refOps = .ok new ∧
      optOps.flatMap physicalWrites = refOps.flatMap physicalWrites ∧
      optOps.flatMap physicalInitializations = refOps.flatMap physicalInitializations := by
  obtain ⟨optOps, hopt, hoptRun⟩ := compatible_emit_correct semantic physical old new hc
  obtain ⟨refOps, href, hrefRun⟩ := compatible_emitReference_correct semantic physical old new hc
  exact ⟨optOps, refOps, hopt, href, hoptRun, hrefRun,
    (emit_writes semantic physical old new optOps hopt).trans
      (emitReference_writes semantic physical old new refOps href).symm,
    (emit_initializations semantic physical old new optOps hopt).trans
      (emitReference_initializations semantic physical old new refOps href).symm⟩

theorem no_initialization_kept (semantic : HostForest) (physical old new : HState) (ops : List Op)
    (h : emit semantic physical.forest old new = .ok ops) (id : NodeId)
    (hkeep : old.forest.contains id = true) (value : String) :
    (id, value) ∉ ops.flatMap physicalInitializations := by
  rw [emit_initializations _ _ _ _ _ h]
  intro hm
  obtain ⟨op, hop, hm⟩ := List.mem_flatMap.mp hm
  unfold createFresh at hop
  obtain ⟨⟨key, props⟩, hlabel, rfl⟩ := List.mem_map.mp hop
  have habs := (List.mem_filter.mp hlabel).2
  cases props <;> simp [physicalInitializations] at hm
  · rename_i full
    cases hi : full.input? <;> simp [hi] at hm
    obtain ⟨rfl, rfl⟩ := hm
    simp [hkeep] at habs

end Complete
/-- Committed props always retain the complete application semantics. -/
def committedNode (_records : List TextRecord) (label : NodeId × Segment × TargetNode E F) :
    NodeId × Segment × TargetNode E F := label

def committedNew (records : List TextRecord) (mounted : Mounted E F) : Mounted E F :=
  mounted.map (committedNode records)

theorem committedNode_sameShape (records : List TextRecord) :
    SameMountedShape (committedNode (E := E) (F := F) records) := by
  intro label
  obtain ⟨id, seg, node⟩ := label
  cases node <;> simp [committedNode, effectiveNode, TargetNode.mapInputValue, TargetNode.kind]

theorem compatible_committed (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord)
    (hNew : ValidMounted newAllocation new)
    (hc : Compatible (hostState oldAllocation (observedOld staged old))
      (hostState newAllocation (effectiveNew staged new))) :
    Compatible (hostState oldAllocation (observedOld staged old))
      (hostState newAllocation (committedNew staged new)) := by
  let effective := effectiveNode (E := E) (F := F) staged
  let committed := committedNode (E := E) (F := F) staged
  have he := effectiveNode_sameShape (E := E) (F := F) staged
  have hs := committedNode_sameShape (E := E) (F := F) staged
  rcases hc with ⟨ho, _, hepoch, hcap, hnext, hcommon, hfresh⟩
  refine ⟨ho, hostState_valid newAllocation (new.map committed)
    (ValidMounted_map_sameShape committed hs newAllocation new hNew), hepoch, hcap, hnext, ?_, ?_⟩
  · intro id hold hnew
    have hraw : (hostState newAllocation new).forest.contains id = true := by
      change (hostState newAllocation (new.map committed)).forest.contains id = true at hnew
      rwa [hostState_map_contains_sameShape committed hs] at hnew
    have heff : (hostState newAllocation (effectiveNew staged new)).forest.contains id = true := by
      change (hostState newAllocation (new.map effective)).forest.contains id = true
      rwa [hostState_map_contains_sameShape effective he]
    have hce := hcommon id hold heff
    have heo := hostState_map_observations_sameShape effective he newAllocation new hNew id hraw
    have hso := hostState_map_observations_sameShape committed hs newAllocation new hNew id hraw
    exact ⟨hce.1.trans (heo.1.trans hso.1.symm), hce.2.trans (heo.2.trans hso.2.symm)⟩
  · change (((hostState newAllocation (new.map committed)).forest.ids.filter
      (fun id => !(hostState oldAllocation (observedOld staged old)).forest.contains id)).map NodeId.serial) =
      List.range' oldAllocation.nextId (newAllocation.nextId - oldAllocation.nextId)
    change (((hostState newAllocation (new.map effective)).forest.ids.filter
      (fun id => !(hostState oldAllocation (observedOld staged old)).forest.contains id)).map NodeId.serial) =
      List.range' oldAllocation.nextId (newAllocation.nextId - oldAllocation.nextId) at hfresh
    rw [hostState_map_ids_sameShape committed hs, ← hostState_map_ids_sameShape effective he]
    exact hfresh

/-- Production diff uses complete semantic target props and separate physical
observations in the same deterministic kept-node traversal. -/
def emitPresented (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord) : Except HostErr (List Op) :=
  Complete.emit (eraseMounted old) (eraseMounted (effectiveNew staged new))
    (hostState oldAllocation (observedOld staged old))
    (hostState newAllocation (committedNew staged new))

theorem emitPresented_correct (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord)
    (hNew : ValidMounted newAllocation new)
    (hc : Compatible (hostState oldAllocation (observedOld staged old))
      (hostState newAllocation (effectiveNew staged new))) :
    ∃ ops, emitPresented oldAllocation newAllocation old new staged = .ok ops ∧
      runBatch (hostState oldAllocation (observedOld staged old)) ops =
        .ok (hostState newAllocation (committedNew staged new)) :=
  Complete.compatible_emit_correct _ _ _ _
    (compatible_committed oldAllocation newAllocation old new staged hNew hc)

set_option maxHeartbeats 300000 in
/-- The emitted whole batch executes from the full committed old replica. -/
theorem emitPresented_actual_correct (oldAllocation newAllocation : Allocation)
    (old new : Mounted E F) (staged : List TextRecord)
    (hOld : ValidMounted oldAllocation old) (hNew : ValidMounted newAllocation new)
    (hc : Compatible (hostState oldAllocation (observedOld staged old))
      (hostState newAllocation (effectiveNew staged new))) :
    ∃ ops, emitPresented oldAllocation newAllocation old new staged = .ok ops ∧
      runBatch (hostState oldAllocation old) ops =
        .ok (hostState newAllocation (committedNew staged new)) := by
  have hm := compatible_committed oldAllocation newAllocation old new staged hNew hc
  have hcontains := hostState_map_contains_sameShape (observedNode (E := E) (F := F) staged)
    (observedNode_sameShape staged) oldAllocation old
  have hids := hostState_map_ids_sameShape (observedNode (E := E) (F := F) staged)
    (observedNode_sameShape staged) oldAllocation old
  have ha : Compatible (hostState oldAllocation old)
      (hostState newAllocation (committedNew staged new)) := by
    refine ⟨hostState_valid _ _ hOld, hm.2.1, hm.2.2.1, hm.2.2.2.1,
      hm.2.2.2.2.1, ?_, ?_⟩
    · intro id hold hnew
      have ho : (hostState oldAllocation (observedOld staged old)).forest.contains id = true :=
        (hcontains id).trans hold
      have hx := hm.2.2.2.2.2.1 id ho hnew
      have hy := hostState_map_observations_sameShape (observedNode staged)
        (observedNode_sameShape staged) oldAllocation old hOld id hold
      exact ⟨hy.1.symm.trans hx.1, hy.2.symm.trans hx.2⟩
    · have hh := hm.2.2.2.2.2.2
      have hc' : ∀ id, (eraseMounted (observedOld staged old)).contains id =
          (eraseMounted old).contains id := hcontains
      simpa only [hostState, hc'] using hh
  have hs : Complete.skeleton (eraseMounted old) =
      Complete.skeleton (eraseMounted (observedOld staged old)) := by
    simp only [Complete.skeleton, eraseMounted, observedOld, Forest.map_comp]
    apply congrArg (fun f => old.map f)
    funext label
    exact ((observedNode_sameShape staged) label).1.symm
  have hr : ∀ id prior, (eraseMounted (observedOld staged old)).propsOf id = some prior →
      ∃ full, (eraseMounted old).propsOf id = some full ∧ Complete.SemanticBaseline full prior := by
    intro id prior hp
    have hmem := HostForest.mem_of_propsOf_eq_some _ _ _ hp
    simp only [eraseMounted, observedOld, Forest.labels_map, List.map_map] at hmem
    obtain ⟨label, hl, heq⟩ := List.mem_map.mp hmem
    have hid : label.1 = id := ((observedNode_sameShape staged label).1).symm.trans
      (congrArg Prod.fst heq)
    have hp' : (observedNode staged label).2.2.props = prior := congrArg Prod.snd heq
    refine ⟨label.2.2.props, ?_, ?_⟩
    · apply HostForest.propsOf_of_mem _ _ _ (hostState_valid _ _ hOld).2.1
      change (id, label.2.2.props) ∈ (eraseMounted old).labels
      simp only [eraseMounted, Forest.labels_map]
      exact List.mem_map.mpr ⟨label, hl, Prod.ext hid rfl⟩
    · simpa only [hp'] using Complete.SemanticBaseline_observedNode staged label
  exact Complete.compatible_emit_actual_correct
    (eraseMounted (effectiveNew staged new))
    (hostState oldAllocation old)
    (hostState oldAllocation (observedOld staged old))
    (hostState newAllocation (committedNew staged new)) ha hm hs hr

end Lakeport.Host.Renderer
