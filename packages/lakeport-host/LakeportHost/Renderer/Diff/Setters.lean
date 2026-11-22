import LakeportHost.Renderer.Diff.RemoveCreate

namespace Lakeport.Host.Renderer
open HostForest

/-- A kept input yields one value operation exactly when its value changes.
    Metadata is a separate observable field and has a separate operation. -/
def propsDiff (id : NodeId) (before after : Host.Props) : List Host.Op :=
  match before, after with
  | .text a, .text b => if a == b then [] else [.setText id b]
  | .element a, .element b => if a == b then [] else [.setElement id b .preserve]
  | _, _ => []

def propsKind : Host.Props → Host.Kind
  | .text _ => .text
  | .element p => .element (Host.elementCategory p.content)

def IsSetter : Host.Op → Prop
  | .setText _ _ => True
  | .setElement _ _ _ => True
  | _ => False

def IsPlace : Host.Op → Prop
  | .place _ _ _ => True
  | _ => False

theorem propsDiff_setters (id : NodeId) (before after : Host.Props)
    (op : Host.Op) (h : op ∈ propsDiff id before after) :
    IsSetter op := by
  cases before <;> cases after <;>
    simp_all [propsDiff, IsSetter, List.mem_append]

theorem runOp_setter_frame (s next : HState) (op : Host.Op)
    (hsetter : IsSetter op) (hrun : runOp s op = .ok next) :
    next.epoch = s.epoch ∧ next.nextId = s.nextId ∧
    next.capacity = s.capacity ∧
    next.forest.ids = s.forest.ids ∧
    next.forest.rootIds = s.forest.rootIds ∧
    (∀ id, next.forest.kidsOf id = s.forest.kidsOf id) := by
  have hchange : ∃ id p, next = {s with forest := s.forest.changeProps id p} := by
    cases op with
    | create _ _ => simp [IsSetter] at hsetter
    | remove _ => simp [IsSetter] at hsetter
    | place _ _ _ => simp [IsSetter] at hsetter
    | setElement id props policy =>
      cases hp : s.forest.propsOf id with
      | none => simp [runOp, hp, optionOrError, bind, Except.bind] at hrun
      | some old =>
        cases old <;> simp only [runOp, hp, optionOrError, bind, Except.bind] at hrun
        all_goals try contradiction
        repeat' (split at hrun <;> simp_all)
        all_goals by_cases hl : (s.forest.changeProps id (.element props)).childrenLegal <;> simp_all
        all_goals exact ⟨id, .element props, Except.ok.inj hrun.symm⟩
    | setText id value =>
      exact ⟨id, .text value, runOp_setText_eq s next id value hrun⟩
  obtain ⟨id, p, hnext⟩ := hchange
  rw [hnext]
  simp [HostForest.ids_changeProps, HostForest.rootIds_changeProps,
    HostForest.kidsOf_changeProps]

theorem runBatch_setters_frame (s next : HState) (ops : List Host.Op)
    (hsetters : ∀ op ∈ ops, IsSetter op)
    (hrun : runBatch s ops = .ok next) :
    next.epoch = s.epoch ∧ next.nextId = s.nextId ∧
    next.capacity = s.capacity ∧
    next.forest.ids = s.forest.ids ∧
    next.forest.rootIds = s.forest.rootIds ∧
    (∀ id, next.forest.kidsOf id = s.forest.kidsOf id) := by
  induction ops generalizing s with
  | nil =>
    simp [runBatch] at hrun
    subst next
    simp
  | cons op rest ih =>
    cases hop : runOp s op with
    | error e => simp [runBatch, hop, bind, Except.bind] at hrun
    | ok mid =>
      have hrest : runBatch mid rest = .ok next := by
        simpa [runBatch, hop, bind, Except.bind] using hrun
      obtain ⟨he1, hn1, hc1, hi1, hr1, hk1⟩ :=
        runOp_setter_frame s mid op (hsetters op (by simp)) hop
      obtain ⟨he2, hn2, hc2, hi2, hr2, hk2⟩ :=
        ih mid (by intro x hx; exact hsetters x (by simp [hx])) hrest
      exact ⟨he2.trans he1, hn2.trans hn1, hc2.trans hc1,
        hi2.trans hi1,
        hr2.trans hr1, by intro id; exact (hk2 id).trans (hk1 id)⟩

theorem propsDiff_text_success (s : HState) (id : NodeId)
    (before after : String) (hv : HValid s)
    (hprops : s.forest.propsOf id = some (.text before)) :
    ∃ done, runBatch s (propsDiff id (.text before) (.text after)) = .ok done ∧
      done.forest.propsOf id = some (.text after) ∧
      (∀ other, other ≠ id → done.forest.propsOf other = s.forest.propsOf other) := by
  by_cases heq : before = after
  · subst after
    exact ⟨s, by simp [propsDiff, runBatch], hprops, by intros; rfl⟩
  · let done : HState := {s with forest := s.forest.changeProps id (.text after)}
    refine ⟨done, ?_, ?_, ?_⟩
    · have hb : (before == after) = false := by simpa using heq
      simp [propsDiff, hb, runBatch, runOp, optionOrError, hprops,
        bind, Except.bind, Except.pure, pure, Pure.pure, done]
    · exact HostForest.propsOf_changeProps_target s.forest id
        (.text before) (.text after) hv.2.1 hprops
    · intro other hneq
      exact HostForest.propsOf_changeProps_other_all s.forest id other
        (.text after) hv.2.1 hneq

theorem propsDiff_success (s : HState) (id : NodeId)
    (before after : Host.Props) (hv : HValid s)
    (hprops : s.forest.propsOf id = some before)
    (hkind : propsKind before = propsKind after) :
    ∃ done, runBatch s (propsDiff id before after) = .ok done ∧
      done.forest.propsOf id = some after ∧
      (∀ other, other ≠ id → done.forest.propsOf other = s.forest.propsOf other) := by
  cases before <;> cases after <;> simp [propsKind] at hkind <;> try omega
  · exact propsDiff_text_success s id _ _ hv hprops
  · rename_i a b
    have hmount : a.content.mountKey = b.content.mountKey := hkind
    have hcap := Host.Props.same_kind_allowsChildren (.element a) (.element b)
      (by simpa [Host.Props.kind, propsKind] using hkind)
    by_cases heq : a = b
    · subst b
      exact ⟨s, by simp [propsDiff], hprops, by intros; rfl⟩
    · let done : HState := {s with forest := s.forest.changeProps id (.element b)}
      have hvd : HValid done := changeProps_valid s id (.element a) (.element b) hv hprops
        (by rw [hcap])
      refine ⟨done, ?_, ?_, ?_⟩
      · simp [propsDiff, heq, runBatch, runOp, hprops, optionOrError,
          Host.validValueWrite, hmount, ViewApi.ElementProps.valid, hvd.2.2.2, bind, Except.bind, done,
          Except.pure, pure, Pure.pure]
      · exact HostForest.propsOf_changeProps_target s.forest id _ _ hv.2.1 hprops
      · intro other hneq
        exact HostForest.propsOf_changeProps_other_all s.forest id other _ hv.2.1 hneq


def setKeptLabels (old : HostForest) (labels : List (NodeId × Host.Props)) :
    List Host.Op :=
  labels.flatMap fun (id, props) =>
    match old.propsOf id with
    | none => []
    | some prior => propsDiff id prior props

def setKept (old new : HostForest) : List Host.Op :=
  setKeptLabels old new.labels

theorem setKeptLabels_setters (old : HostForest)
    (labels : List (NodeId × Host.Props)) (op : Host.Op)
    (h : op ∈ setKeptLabels old labels) : IsSetter op := by
  unfold setKeptLabels at h
  obtain ⟨a, _, hop⟩ := List.mem_flatMap.mp h
  rcases a with ⟨id, props⟩
  cases hp : old.propsOf id with
  | none => simp [hp] at hop
  | some prior =>
    exact propsDiff_setters id prior props op (by simpa [hp] using hop)

theorem setKeptLabels_success (old : HostForest)
    (labels : List (NodeId × Host.Props)) (s : HState)
    (hv : HValid s) (hnodup : (labels.map Prod.fst).Nodup)
    (hkept : ∀ a ∈ labels, ∀ prior, old.propsOf a.1 = some prior →
      s.forest.propsOf a.1 = some prior ∧ propsKind prior = propsKind a.2)
    (hfresh : ∀ a ∈ labels, old.propsOf a.1 = none →
      s.forest.propsOf a.1 = some a.2) :
    ∃ done, runBatch s (setKeptLabels old labels) = .ok done ∧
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
      | some prior => propsDiff a.1 prior a.2
    have hone : ∃ mid, runBatch s one = .ok mid ∧
        mid.forest.propsOf a.1 = some a.2 ∧
        (∀ id, id ≠ a.1 → mid.forest.propsOf id = s.forest.propsOf id) := by
      cases hp : old.propsOf a.1 with
      | none => exact ⟨s, by simp [one, hp], hheadFresh hp, by intros; rfl⟩
      | some prior =>
        obtain ⟨hcurrent, hkind⟩ := hheadKept prior hp
        simpa [one, hp] using propsDiff_success s a.1 prior a.2 hv hcurrent hkind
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

theorem compatible_base_props_ready (old new base : HState)
    (hc : Compatible old new) (hvbase : HValid base)
    (hforest : base.forest = appendLabels (trim old.forest new.forest)
      (freshLabels old.forest new.forest)) :
    (∀ a ∈ new.forest.labels, ∀ prior,
      old.forest.propsOf a.1 = some prior →
      base.forest.propsOf a.1 = some prior ∧
      propsKind prior = propsKind a.2) ∧
    (∀ a ∈ new.forest.labels, old.forest.propsOf a.1 = none →
      base.forest.propsOf a.1 = some a.2) := by
  rcases hc with ⟨hvold, hvnew, hepoch, hcap, hnext, hreused, hfreshrange⟩
  constructor
  · intro a ha prior hprior
    have hnewProps : new.forest.propsOf a.1 = some a.2 :=
      HostForest.propsOf_of_mem new.forest a.1 a.2 hvnew.2.1 ha
    have hnewMem : a.1 ∈ new.forest.ids :=
      List.mem_map.mpr ⟨a, ha, rfl⟩
    have hnewContains : new.forest.contains a.1 = true := by
      simpa [HostForest.contains] using hnewMem
    have hpriorMem := HostForest.mem_of_propsOf_eq_some old.forest a.1 prior hprior
    have holdMem : a.1 ∈ old.forest.ids :=
      List.mem_map.mpr ⟨(a.1, prior), hpriorMem, rfl⟩
    have holdContains : old.forest.contains a.1 = true := by
      simpa [HostForest.contains] using holdMem
    obtain ⟨_, hkind⟩ := hreused a.1 holdContains hnewContains
    have hkind' : propsKind prior = propsKind a.2 := by
      change (old.forest.propsOf a.1).map Host.Props.kind =
        (new.forest.propsOf a.1).map Host.Props.kind at hkind
      rw [hprior, hnewProps] at hkind
      exact Option.some.inj hkind
    have htrimMem : a.1 ∈ (trim old.forest new.forest).ids := by
      rw [compatible_trim_ids old new
        ⟨hvold, hvnew, hepoch, hcap, hnext, hreused, hfreshrange⟩]
      exact List.mem_filter.mpr ⟨holdMem, hnewContains⟩
    obtain ⟨b, hb, hbid⟩ := List.mem_map.mp htrimMem
    have hbOld := mem_labels_trim old.forest new.forest b hb
    have hbOld' : (a.1, b.2) ∈ old.forest.labels := by
      cases b with
      | mk bid bp =>
        dsimp at hbid
        subst bid
        exact hbOld
    have hsame := HostForest.propsOf_of_mem old.forest a.1 b.2 hvold.2.1 hbOld'
    have hbProps : b.2 = prior := Option.some.inj (hsame.symm.trans hprior)
    have hbBase : (a.1, prior) ∈ base.forest.labels := by
      rw [hforest, labels_appendLabels]
      apply List.mem_append.mpr
      left
      cases b with
      | mk bid bp =>
        dsimp at hbid hbProps
        subst bid
        subst bp
        exact hb
    exact ⟨HostForest.propsOf_of_mem base.forest a.1 prior hvbase.2.1 hbBase,
      hkind'⟩
  · intro a ha hnone
    have habs := HostForest.contains_false_of_propsOf_none old.forest a.1
      hvold.2.1 hnone
    have hfreshMem : a ∈ freshLabels old.forest new.forest := by
      simp [freshLabels, ha, habs]
    have hbBase : a ∈ base.forest.labels := by
      rw [hforest, labels_appendLabels]
      exact List.mem_append.mpr (Or.inr hfreshMem)
    exact HostForest.propsOf_of_mem base.forest a.1 a.2 hvbase.2.1 hbBase

theorem compatible_base_ids (old new base : HState)
    (hc : Compatible old new)
    (hforest : base.forest = appendLabels (trim old.forest new.forest)
      (freshLabels old.forest new.forest)) (id : NodeId) :
    id ∈ base.forest.ids ↔ id ∈ new.forest.ids := by
  have hlabels : base.forest.ids =
      (trim old.forest new.forest).ids ++
        (freshLabels old.forest new.forest).map Prod.fst := by
    simp [HostForest.ids, hforest, labels_appendLabels, List.map_append]
  rw [hlabels, compatible_trim_ids old new hc]
  constructor
  · intro hm
    rcases List.mem_append.mp hm with htrim | hfresh
    · have hcontains := (List.mem_filter.mp htrim).2
      simpa [HostForest.contains] using hcontains
    · obtain ⟨a, ha, haid⟩ := List.mem_map.mp hfresh
      have hnew : a ∈ new.forest.labels :=
        (List.mem_filter.mp ha).1
      exact List.mem_map.mpr ⟨a, hnew, haid⟩
  · intro hm
    by_cases hold : old.forest.contains id = true
    · apply List.mem_append.mpr
      left
      exact List.mem_filter.mpr ⟨by simpa [HostForest.contains] using hold,
        by simpa [HostForest.contains] using hm⟩
    · have habs : old.forest.contains id = false := by
        cases h : old.forest.contains id <;> simp_all
      obtain ⟨a, ha, haid⟩ := List.mem_map.mp hm
      apply List.mem_append.mpr
      right
      exact List.mem_map.mpr ⟨a,
        by simp [freshLabels, ha, haid, habs], haid⟩

theorem compatible_base_edges (old new base : HState)
    (hc : Compatible old new)
    (hforest : base.forest = appendLabels (trim old.forest new.forest)
      (freshLabels old.forest new.forest)) :
    ∀ parent child, DirectEdge base.forest parent child →
      DirectEdge new.forest parent child := by
  have htrimIds := compatible_trim_ids old new hc
  rcases hc with ⟨hvold, hvnew, _, _, _, hreused, _⟩
  intro parent child hedge
  have htrim : DirectEdge (trim old.forest new.forest) parent child := by
    rw [hforest] at hedge
    exact (directEdge_appendLabels_iff
      (trim old.forest new.forest)
      (freshLabels old.forest new.forest) parent child).mp hedge
  have hold := directEdge_trim_sub old.forest new.forest parent child htrim
  have hchildTrim := directEdge_child_mem (trim old.forest new.forest)
    parent child htrim
  have hchildNew : new.forest.contains child = true := by
    rw [htrimIds] at hchildTrim
    simpa [HostForest.contains] using (List.mem_filter.mp hchildTrim).2
  have hchildOld : old.forest.contains child = true := by
    simpa [HostForest.contains] using
      (directEdge_child_mem old.forest parent child hold)
  have hparentOld := parentOf_directEdge old.forest parent child
    hvold.2.1 hold
  have hparentNew := (hreused child hchildOld hchildNew).1
  rw [hparentOld] at hparentNew
  exact directEdge_of_parentOf new.forest child parent hparentNew.symm

theorem compatible_base_setters_success (old new : HState)
    (hc : Compatible old new) :
    ∃ after, runBatch old
      (removeAbsent old.forest new.forest ++
        createFresh old.forest new.forest ++ setKept old.forest new.forest) =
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
    setKeptLabels_success old.forest new.forest.labels base hvbase
      hc.2.1.2.1 hkept hfresh
  have hsetters : ∀ op ∈ setKept old.forest new.forest, IsSetter op := by
    intro op hop
    apply setKeptLabels_setters old.forest new.forest.labels op
    simpa [setKept] using hop
  have hframe := runBatch_setters_frame base after
    (setKept old.forest new.forest) hsetters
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

theorem compatible_base_setters_edges (old new after : HState)
    (hc : Compatible old new)
    (hrun : runBatch old
      (removeAbsent old.forest new.forest ++
        createFresh old.forest new.forest ++ setKept old.forest new.forest) =
      .ok after) :
    ∀ parent child, DirectEdge after.forest parent child →
      DirectEdge new.forest parent child := by
  obtain ⟨result, hresult, _, _, _, _, _, _, hkids⟩ :=
    compatible_base_setters_success old new hc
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

theorem propsOf_eq_of_target_labels (s target : HState)
    (hvtarget : HValid target)
    (hcontains : ∀ id, s.forest.contains id = target.forest.contains id)
    (hlabels : ∀ a ∈ target.forest.labels,
      s.forest.propsOf a.1 = some a.2) :
    ∀ id, s.forest.propsOf id = target.forest.propsOf id := by
  intro id
  cases hp : target.forest.propsOf id with
  | some props =>
    exact hlabels (id, props)
      (HostForest.mem_of_propsOf_eq_some target.forest id props hp)
  | none =>
    have habs := HostForest.contains_false_of_propsOf_none target.forest id
      hvtarget.2.1 hp
    have hsabs : s.forest.contains id = false := by
      rw [hcontains id]
      exact habs
    exact HostForest.propsOf_none_of_contains_false s.forest id hsabs


end Lakeport.Host.Renderer
