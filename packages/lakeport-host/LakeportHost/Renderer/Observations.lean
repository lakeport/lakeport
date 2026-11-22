import LakeportHost.Renderer.Operations

namespace Lakeport.Host.Renderer.HostForest

/-- A node and its exact child forest occur somewhere in a sibling forest. -/
def NodeOccurs : HostForest → NodeId → HostForest → Prop
  | .nil, _, _ => False
  | .node a own rest, id, kids =>
      (a.1 = id ∧ own = kids) ∨ NodeOccurs own id kids ∨ NodeOccurs rest id kids

theorem nodeOccurs_mem (f : HostForest) (id : NodeId) (kids : HostForest)
    (h : NodeOccurs f id kids) : id ∈ f.ids := by
  induction f with
  | nil => cases h
  | node a own rest ihOwn ihRest =>
      rcases h with hhead | hown | hrest
      · have ht : id ∈ a.1 :: (ids own ++ ids rest) := by simp [hhead.1]
        simpa [ids, Forest.labels, List.map_append] using ht
      · have ht : id ∈ a.1 :: (ids own ++ ids rest) := by simp [ihOwn hown]
        simpa [ids, Forest.labels, List.map_append] using ht
      · have ht : id ∈ a.1 :: (ids own ++ ids rest) := by simp [ihRest hrest]
        simpa [ids, Forest.labels, List.map_append] using ht

theorem kidsOf_of_nodeOccurs (f : HostForest) (id : NodeId)
    (kids : HostForest) (hnodup : f.ids.Nodup)
    (h : NodeOccurs f id kids) : f.kidsOf id = some (rootIds kids) := by
  induction f with
  | nil => cases h
  | node a own rest ihOwn ihRest =>
      have hn : (a.1 :: (ids own ++ ids rest)).Nodup := by
        simpa [ids, Forest.labels, List.map_append] using hnodup
      obtain ⟨hheadNot, htail⟩ := List.nodup_cons.mp hn
      obtain ⟨hownNodup, hrestNodup, hdisj⟩ := List.nodup_append.mp htail
      rcases h with hhead | hown | hrest
      · rcases hhead with ⟨hid, rfl⟩
        simp [kidsOf, hid]
      · have hmem := nodeOccurs_mem own id kids hown
        have hneq : a.1 ≠ id := by
          intro heq
          exact hheadNot (List.mem_append.mpr (Or.inl (heq ▸ hmem)))
        simp [kidsOf, hneq, ihOwn hownNodup hown]
      · have hmem := nodeOccurs_mem rest id kids hrest
        have hneq : a.1 ≠ id := by
          intro heq
          exact hheadNot (List.mem_append.mpr (Or.inr (heq ▸ hmem)))
        have habsent : id ∉ ids own := by
          intro hm
          exact (hdisj id hm id hmem) rfl
        simp [kidsOf, hneq, kidsOf_absent own id habsent,
          ihRest hrestNodup hrest]

private def KidsSub (sub ambient : HostForest) : Prop :=
  ∀ id kids, NodeOccurs sub id kids → ambient.kidsOf id = some (rootIds kids)

private def PropsSub (sub ambient : HostForest) : Prop :=
  ∀ label ∈ sub.labels, ambient.propsOf label.1 = some label.2

private theorem kidsSub_self (f : HostForest) (hnodup : f.ids.Nodup) :
    KidsSub f f := by
  intro id kids h
  exact kidsOf_of_nodeOccurs f id kids hnodup h

private theorem propsSub_self (f : HostForest) (hnodup : f.ids.Nodup) :
    PropsSub f f := by
  intro label h
  exact propsOf_of_mem f label.1 label.2 hnodup h

private theorem kidsSub_children (ambient : HostForest)
    (head : NodeId × Host.Props) (own rest : HostForest)
    (h : KidsSub (.node head own rest) ambient) : KidsSub own ambient := by
  intro id kids ho
  exact h id kids (Or.inr (Or.inl ho))

private theorem kidsSub_siblings (ambient : HostForest)
    (head : NodeId × Host.Props) (own rest : HostForest)
    (h : KidsSub (.node head own rest) ambient) : KidsSub rest ambient := by
  intro id kids ho
  exact h id kids (Or.inr (Or.inr ho))

private theorem propsSub_children (ambient : HostForest)
    (head : NodeId × Host.Props) (own rest : HostForest)
    (h : PropsSub (.node head own rest) ambient) : PropsSub own ambient := by
  intro label hm
  exact h label (by simp [Forest.labels, hm])

private theorem propsSub_siblings (ambient : HostForest)
    (head : NodeId × Host.Props) (own rest : HostForest)
    (h : PropsSub (.node head own rest) ambient) : PropsSub rest ambient := by
  intro label hm
  exact h label (by simp [Forest.labels, hm])

private theorem ext_aux (ambientA ambientB : HostForest)
    (hk : ∀ id, ambientA.kidsOf id = ambientB.kidsOf id)
    (hp : ∀ id, ambientA.propsOf id = ambientB.propsOf id)
    (a b : HostForest) (hka : KidsSub a ambientA)
    (hkb : KidsSub b ambientB) (hpa : PropsSub a ambientA)
    (hpb : PropsSub b ambientB) (hroot : a.rootIds = b.rootIds) : a = b := by
  induction a generalizing b with
  | nil =>
      cases b with
      | nil => rfl
      | node label kids rest => simp [rootIds] at hroot
  | node label kids rest ihKids ihRest =>
      cases b with
      | nil => simp [rootIds] at hroot
      | node labelB kidsB restB =>
          have hrootHead : label.1 = labelB.1 := by
            simpa [rootIds] using congrArg List.head? hroot
          have hrootRest : rootIds rest = rootIds restB := by
            simpa [rootIds, hrootHead] using hroot
          have hpropsA : ambientA.propsOf label.1 = some label.2 :=
            hpa label (by simp [Forest.labels])
          have hpropsB : ambientB.propsOf labelB.1 = some labelB.2 :=
            hpb labelB (by simp [Forest.labels])
          have hprops : label.2 = labelB.2 := by
            rw [hp label.1, hrootHead] at hpropsA
            exact Option.some.inj (hpropsA.symm.trans hpropsB)
          have hlabel : label = labelB := by
            cases label; cases labelB; simp_all
          have hkidsA : ambientA.kidsOf label.1 = some (rootIds kids) :=
            hka label.1 kids (Or.inl ⟨rfl, rfl⟩)
          have hkidsB : ambientB.kidsOf labelB.1 = some (rootIds kidsB) :=
            hkb labelB.1 kidsB (Or.inl ⟨rfl, rfl⟩)
          have hkidRoots : rootIds kids = rootIds kidsB := by
            rw [hk label.1, hrootHead] at hkidsA
            exact Option.some.inj (hkidsA.symm.trans hkidsB)
          have hkidsEq := ihKids kidsB
            (kidsSub_children ambientA label kids rest hka)
            (kidsSub_children ambientB labelB kidsB restB hkb)
            (propsSub_children ambientA label kids rest hpa)
            (propsSub_children ambientB labelB kidsB restB hpb) hkidRoots
          have hrestEq := ihRest restB
            (kidsSub_siblings ambientA label kids rest hka)
            (kidsSub_siblings ambientB labelB kidsB restB hkb)
            (propsSub_siblings ambientA label kids rest hpa)
            (propsSub_siblings ambientB labelB kidsB restB hpb) hrootRest
          subst labelB
          subst kidsB
          subst restB
          rfl

theorem ext_of_observations (a b : HostForest)
    (hna : a.ids.Nodup) (hnb : b.ids.Nodup)
    (hroot : a.rootIds = b.rootIds)
    (hk : ∀ id, a.kidsOf id = b.kidsOf id)
    (hp : ∀ id, a.propsOf id = b.propsOf id) : a = b := by
  exact ext_aux a b hk hp a b (kidsSub_self a hna) (kidsSub_self b hnb)
    (propsSub_self a hna) (propsSub_self b hnb) hroot

end Lakeport.Host.Renderer.HostForest
