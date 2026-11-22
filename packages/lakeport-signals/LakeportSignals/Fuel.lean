import LakeportSignals.Semantics

namespace Lakeport.Signals

/-- The remainder proof prevents a child evaluator from minting budget. -/
inductive Res (α : Type) (budget : Nat) where
  | done (outcome : Outcome α) (direct : List DirectObs)
      (footprint : List RawHandle) (rem : Nat) (bound : rem ≤ budget)
  | outOfFuel

/-- Sequential free-tree interpreter. Each demanded read costs one step. -/
def runBody (enter : {c : DataCode} → List RawHandle → TypedHandle c →
      (budget : Nat) → Res (Val ds c) budget)
    (S : List RawHandle) (program : ReadM ds α) (budget : Nat) : Res α budget :=
  match program, budget with
  | .pure value, budget => .done (.ok value) [] [] budget (Nat.le_refl _)
  | .read _ _, 0 => .outOfFuel
  | .read h next, budget + 1 =>
    match enter S h budget with
    | .outOfFuel => .outOfFuel
    | .done (.fault error) _ foot rem bound =>
        .done (.fault error) [.failed h.val error] foot rem
          (Nat.le_trans bound (Nat.le_succ _))
    | .done (.ok value) _ foot rem bound =>
      match runBody enter S (next value) rem with
      | .outOfFuel => .outOfFuel
      | .done outcome direct tailFoot tailRem tailBound =>
        .done outcome (.saw (observe h value) :: direct)
          (foot ++ tailFoot) tailRem
          (Nat.le_trans tailBound (Nat.le_trans bound (Nat.le_succ _)))
termination_by budget
decreasing_by omega

/-- One derived-node entry costs one step. The value callback handles recursive
    demands at the caller's chosen smaller depth. -/
def runNode (R : CheckedRegistry ds ep)
    (enter : {c : DataCode} → List RawHandle → TypedHandle c →
      (budget : Nat) → Res (Val ds c) budget)
    (S : List RawHandle) (h : TypedHandle c) (data : NodeInstance ds)
    (budget : Nat) : Res (Val ds c) budget :=
  match budget with
  | 0 => .outOfFuel
  | budget + 1 =>
    match activate R h data with
    | .error _ =>
        .done (.fault (.activation h.val)) [] [] budget (Nat.le_succ _)
    | .ok body =>
      match runBody enter (h.val :: S) body budget with
      | .outOfFuel => .outOfFuel
      | .done outcome direct foot rem bound =>
          .done outcome direct foot rem (Nat.le_trans bound (Nat.le_succ _))

/-- Derived nodes cost one step and one unit of recursion depth, including
    activation rejection. Source and identity faults cost zero. -/
def valAt (g : Graph ds) (R : CheckedRegistry ds ep) (depth : Nat)
    (S : List RawHandle) (h : TypedHandle c) (budget : Nat) :
    Res (Val ds c) budget :=
  if h.val ∈ S then
    .done (.fault (.cycle h.val)) [] [h.val] budget (Nat.le_refl _)
  else
    match resolve g.authority h.val c with
    | .error err =>
        .done (.fault (.resolution h.val err)) [] [h.val] budget (Nat.le_refl _)
    | .ok _ =>
      match g.lookup h.val with
      | none => .done (.fault (.missing h.val)) [] [h.val] budget (Nat.le_refl _)
      | some (.source none) =>
          .done (.fault (.unavailable h.val)) [] [h.val] budget (Nat.le_refl _)
      | some (.source (some term)) =>
        if hw : WT ds c term then
          .done (.ok ⟨term, hw⟩) [] [h.val] budget (Nat.le_refl _)
        else .done (.fault (.illTyped h.val)) [] [h.val] budget (Nat.le_refl _)
      | some (.node data) =>
        match depth with
        | 0 => .outOfFuel
        | depth + 1 =>
          match runNode R (fun S' h' b => valAt g R depth S' h' b)
              S h data budget with
          | .outOfFuel => .outOfFuel
          | .done outcome _ foot rem bound =>
              .done outcome [] (h.val :: foot) rem bound
termination_by depth
decreasing_by omega

/-- A value projection has no direct observations of its own. Its footprint
    records all demands; `runNode` exposes the node body's direct observations. -/
def evalFuel (g : Graph ds) (R : CheckedRegistry ds ep) (fuel : Nat)
    (h : TypedHandle c) : Res (Val ds c) fuel :=
  valAt g R fuel [] h fuel

def evalBodyFuel (g : Graph ds) (R : CheckedRegistry ds ep) (fuel : Nat)
    (S : List RawHandle) (program : ReadM ds α) : Res α fuel :=
  runBody (fun S' h b => valAt g R fuel S' h b) S program fuel

/-- A successful generic body run is semantic whenever its value callback is. -/
theorem runBody_sound (g : Graph ds) (R : CheckedRegistry ds ep)
    (enter : {c : DataCode} → List RawHandle → TypedHandle c →
      (budget : Nat) → Res (Val ds c) budget)
    (enterSound : ∀ (c : DataCode) (S : List RawHandle) (h : TypedHandle c)
      (budget : Nat) (outcome : Outcome (Val ds c)) (direct : List DirectObs)
      (foot : List RawHandle) (rem : Nat) (bound : rem ≤ budget),
      enter S h budget = .done outcome direct foot rem bound →
      ValOf g R S h outcome foot) :
    ∀ (budget : Nat) (S : List RawHandle) (α : Type)
      (program : ReadM ds α) (outcome : Outcome α)
      (direct : List DirectObs) (foot : List RawHandle)
      (rem : Nat) (bound : rem ≤ budget),
      runBody enter S program budget = .done outcome direct foot rem bound →
      RunBody g R S program outcome direct foot := by
  intro budget
  induction budget using Nat.strongRecOn with
  | ind budget ih =>
    intro S α program outcome direct foot rem bound done
    cases program with
    | pure value =>
      simp only [runBody, Res.done.injEq] at done
      rcases done with ⟨rfl, rfl, rfl, rfl⟩
      exact .body_pure value
    | @read c h next =>
      cases budget with
      | zero => simp [runBody] at done
      | succ b =>
        cases he : enter S h b with
        | outOfFuel => simp [runBody, he] at done
        | done readOutcome readDirect readFoot readRem readBound =>
          cases readOutcome with
          | fault err =>
            simp only [runBody, he, Res.done.injEq] at done
            rcases done with ⟨rfl, rfl, rfl, rfl⟩
            exact .body_read_fault h next err readFoot
              (enterSound c S h b (.fault err) readDirect readFoot readRem readBound he)
          | ok value =>
            cases ht : runBody enter S (next value) readRem with
            | outOfFuel => simp [runBody, he, ht] at done
            | done tailOutcome tailDirect tailFoot tailRem tailBound =>
              simp only [runBody, he, ht, Res.done.injEq] at done
              rcases done with ⟨rfl, rfl, rfl, rfl⟩
              apply Ev.body_read_ok h next value tailOutcome tailDirect readFoot tailFoot
              · exact enterSound c S h b (.ok value) readDirect readFoot readRem readBound he
              · exact ih readRem (Nat.lt_of_le_of_lt readBound (Nat.lt_succ_self b))
                  S α (next value) tailOutcome tailDirect tailFoot tailRem tailBound ht

theorem runNode_sound (g : Graph ds) (R : CheckedRegistry ds ep)
    (enter : {c : DataCode} → List RawHandle → TypedHandle c →
      (budget : Nat) → Res (Val ds c) budget)
    (enterSound : ∀ (c : DataCode) (S : List RawHandle) (h : TypedHandle c)
      (budget : Nat) (outcome : Outcome (Val ds c)) (direct : List DirectObs)
      (foot : List RawHandle) (rem : Nat) (bound : rem ≤ budget),
      enter S h budget = .done outcome direct foot rem bound →
      ValOf g R S h outcome foot)
    (S : List RawHandle) (h : TypedHandle c) (data : NodeInstance ds)
    (budget : Nat) (outcome : Outcome (Val ds c)) (direct : List DirectObs)
    (foot : List RawHandle) (rem : Nat) (bound : rem ≤ budget)
    (done : runNode R enter S h data budget = .done outcome direct foot rem bound) :
    EvNode g R S h data outcome direct foot := by
  cases budget with
  | zero => simp [runNode] at done
  | succ b =>
    cases ha : activate R h data with
    | error err =>
      simp only [runNode, ha, Res.done.injEq] at done
      rcases done with ⟨rfl, rfl, rfl, rfl⟩
      apply Ev.node_reject
      intro existsBody
      rcases existsBody with ⟨body, activated⟩
      exact nomatch (activate_complete R h data body activated).symm.trans ha
    | ok body =>
      cases hr : runBody enter (h.val :: S) body b with
      | outOfFuel => simp [runNode, ha, hr] at done
      | done bodyOutcome bodyDirect bodyFoot bodyRem bodyBound =>
        simp only [runNode, ha, hr, Res.done.injEq] at done
        rcases done with ⟨rfl, rfl, rfl, rfl⟩
        apply Ev.node_run h data body bodyOutcome bodyDirect bodyFoot
        · exact activate_sound R h data body ha
        · exact runBody_sound g R enter enterSound b (h.val :: S)
            (Val ds c) body bodyOutcome bodyDirect bodyFoot bodyRem bodyBound hr

theorem valAt_sound (g : Graph ds) (R : CheckedRegistry ds ep) :
    ∀ (depth : Nat) (S : List RawHandle) (c : DataCode)
      (h : TypedHandle c) (budget : Nat) (outcome : Outcome (Val ds c))
      (direct : List DirectObs) (foot : List RawHandle)
      (rem : Nat) (bound : rem ≤ budget),
      valAt g R depth S h budget = .done outcome direct foot rem bound →
      direct = [] ∧ ValOf g R S h outcome foot := by
  intro depth
  induction depth using Nat.strongRecOn with
  | ind depth ih =>
    intro S c h budget outcome direct foot rem bound done
    unfold valAt at done
    split at done
    · rename_i seen
      cases done
      exact ⟨rfl, .val_cycle h seen⟩
    · rename_i fresh
      split at done
      · rename_i err bad
        cases done
        exact ⟨rfl, .val_resolution h fresh bad⟩
      · rename_i good
        split at done
        · rename_i absent
          cases done
          exact ⟨rfl, .val_missing h fresh good absent⟩
        · rename_i found
          cases done
          exact ⟨rfl, .val_unavailable h fresh good found⟩
        · rename_i term found
          split at done
          · rename_i wellTyped
            cases done
            exact ⟨rfl, .val_source h term fresh good found wellTyped⟩
          · rename_i bad
            cases done
            exact ⟨rfl, .val_illTyped h term fresh good found bad⟩
        · rename_i data found
          split at done
          · simp at done
          · rename_i d
            split at done
            · simp at done
            · rename_i nodeOutcome nodeDirect nodeFoot nodeRem nodeBound nodeRun
              cases done
              refine ⟨rfl, .val_node h data outcome nodeDirect nodeFoot fresh good found ?_⟩
              apply runNode_sound g R
                (fun S' h' budget' => valAt g R d S' h' budget')
              · intro c' S' h' budget' childOutcome childDirect childFoot childRem childBound childRun
                exact (ih d (by omega) S' c' h' budget' childOutcome childDirect
                  childFoot childRem childBound childRun).2
              · exact nodeRun

/-- Exact cost and minimum node depth for each semantic derivation. The final
    remainder is the caller's extra budget; no partial trace is returned. -/
def FuelComplete (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) : Judg ds → Prop
  | .val h outcome foot =>
      ∃ depth cost, ∀ d k, depth ≤ d →
        ∃ bound : k ≤ cost + k,
          valAt g R d S h (cost + k) = .done outcome [] foot k bound
  | .node h data outcome direct foot =>
      ∃ depth cost, ∀ d k, depth ≤ d →
        ∃ bound : k ≤ cost + k,
          runNode R (fun S' h' b => valAt g R d S' h' b)
            S h data (cost + k) = .done outcome direct foot k bound
  | .body program outcome direct foot =>
      ∃ depth cost, ∀ d k, depth ≤ d →
        ∃ bound : k ≤ cost + k,
          runBody (fun S' h' b => valAt g R d S' h' b)
            S program (cost + k) = .done outcome direct foot k bound

theorem ev_complete (g : Graph ds) (R : CheckedRegistry ds ep)
    (ev : Ev g R S j) : FuelComplete g R S j := by
  induction ev with
  | val_cycle h seen =>
    refine ⟨0, 0, ?_⟩
    intro d k _
    refine ⟨by omega, ?_⟩
    unfold valAt
    simp [seen]
  | val_resolution h fresh bad =>
    refine ⟨0, 0, ?_⟩
    intro d k _
    refine ⟨by omega, ?_⟩
    unfold valAt
    simp [fresh, bad]
  | val_missing h fresh good absent =>
    refine ⟨0, 0, ?_⟩
    intro d k _
    refine ⟨by omega, ?_⟩
    unfold valAt
    simp [fresh, good, absent]
  | val_unavailable h fresh good found =>
    refine ⟨0, 0, ?_⟩
    intro d k _
    refine ⟨by omega, ?_⟩
    unfold valAt
    simp [fresh, good, found]
  | val_source h term fresh good found wellTyped =>
    refine ⟨0, 0, ?_⟩
    intro d k _
    refine ⟨by omega, ?_⟩
    unfold valAt
    simp [fresh, good, found, wellTyped]
  | val_illTyped h term fresh good found bad =>
    refine ⟨0, 0, ?_⟩
    intro d k _
    refine ⟨by omega, ?_⟩
    unfold valAt
    simp [fresh, good, found, bad]
  | val_node h data outcome direct foot fresh good found run ih =>
    rcases ih with ⟨depth, cost, ih⟩
    refine ⟨depth + 1, cost, ?_⟩
    intro d k hdepth
    obtain ⟨d', rfl⟩ : ∃ d', d = d' + 1 := ⟨d - 1, by omega⟩
    have hd : depth ≤ d' := by omega
    obtain ⟨bound, hrun⟩ := ih d' k hd
    refine ⟨bound, ?_⟩
    unfold valAt
    simp [fresh, good, found, hrun]
  | @node_reject stack c h data rejected =>
    refine ⟨0, 1, ?_⟩
    intro d k _
    cases ha : activate R h data with
    | ok body =>
      have act := activate_sound R h data body ha
      exact False.elim (rejected ⟨body, act⟩)
    | error err =>
      have hresult : ∃ bound : k ≤ k + 1,
          runNode R (fun S' h' b => valAt g R d S' h' b)
            stack h data (k + 1) =
            .done (.fault (.activation h.val)) [] [] k bound := by
        exact ⟨Nat.le_succ k, by simp [runNode, ha]⟩
      have e : k + 1 = 1 + k := by omega
      exact Eq.mp (congrArg (fun n => ∃ bound : k ≤ n,
        runNode R (fun S' h' b => valAt g R d S' h' b) stack h data n =
          .done (.fault (.activation h.val)) [] [] k bound) e) hresult
  | @node_run stack c h data body outcome direct foot activated run ih =>
    rcases ih with ⟨depth, cost, ih⟩
    refine ⟨depth, cost + 1, ?_⟩
    intro d k hd
    have ha := activate_complete R h data body activated
    obtain ⟨bound, hbody⟩ := ih d k hd
    have hresult : ∃ bound' : k ≤ (cost + k) + 1,
        runNode R (fun S' h' b => valAt g R d S' h' b)
          stack h data ((cost + k) + 1) =
          .done outcome direct foot k bound' := by
      exact ⟨by omega, by simp [runNode, ha, hbody]⟩
    have e : (cost + k) + 1 = cost + 1 + k := by omega
    exact Eq.mp (congrArg (fun n => ∃ bound' : k ≤ n,
      runNode R (fun S' h' b => valAt g R d S' h' b) stack h data n =
        .done outcome direct foot k bound') e) hresult
  | body_pure value =>
    refine ⟨0, 0, ?_⟩
    intro d k _
    refine ⟨by omega, ?_⟩
    simp [runBody]
  | @body_read_ok stack α c h next value outcome direct readFoot tailFoot read tail ihRead ihTail =>
    rcases ihRead with ⟨depthRead, costRead, ihRead⟩
    rcases ihTail with ⟨depthTail, costTail, ihTail⟩
    refine ⟨max depthRead depthTail, 1 + costRead + costTail, ?_⟩
    intro d k hd
    have hdRead : depthRead ≤ d := Nat.le_trans (Nat.le_max_left _ _) hd
    have hdTail : depthTail ≤ d := Nat.le_trans (Nat.le_max_right _ _) hd
    obtain ⟨readBound, hread⟩ := ihRead d (costTail + k) hdRead
    obtain ⟨tailBound, htail⟩ := ihTail d k hdTail
    have hresult : ∃ bound : k ≤ (costRead + (costTail + k)) + 1,
        runBody (fun S' h' b => valAt g R d S' h' b) stack
          (.read h next) ((costRead + (costTail + k)) + 1) =
          .done outcome (.saw (observe h value) :: direct)
            (readFoot ++ tailFoot) k bound := by
      exact ⟨by omega, by simp [runBody, hread, htail]⟩
    have e : (costRead + (costTail + k)) + 1 =
        1 + costRead + costTail + k := by omega
    exact Eq.mp (congrArg (fun n => ∃ bound : k ≤ n,
      runBody (fun S' h' b => valAt g R d S' h' b) stack
        (.read h next) n =
        .done outcome (.saw (observe h value) :: direct)
          (readFoot ++ tailFoot) k bound) e) hresult
  | @body_read_fault stack α c h next err readFoot read ihRead =>
    rcases ihRead with ⟨depth, cost, ih⟩
    refine ⟨depth, cost + 1, ?_⟩
    intro d k hd
    obtain ⟨readBound, hread⟩ := ih d k hd
    have hresult : ∃ bound : k ≤ (cost + k) + 1,
        runBody (fun S' h' b => valAt g R d S' h' b) stack
          (.read h next) ((cost + k) + 1) =
          .done (.fault err) [.failed h.val err] readFoot k bound := by
      exact ⟨by omega, by simp [runBody, hread]⟩
    have e : (cost + k) + 1 = cost + 1 + k := by omega
    exact Eq.mp (congrArg (fun n => ∃ bound : k ≤ n,
      runBody (fun S' h' b => valAt g R d S' h' b) stack
        (.read h next) n =
        .done (.fault err) [.failed h.val err] readFoot k bound) e) hresult

/-- Increasing the available budget preserves an already completed free-tree
    run when the child callback has the same property. -/
theorem runBody_more
    (enter enter' : {c : DataCode} → List RawHandle → TypedHandle c →
      (budget : Nat) → Res (Val ds c) budget)
    (enterMore : ∀ (c : DataCode) (S : List RawHandle) (h : TypedHandle c)
      (budget : Nat) (outcome : Outcome (Val ds c)) (direct : List DirectObs)
      (foot : List RawHandle) (rem : Nat) (bound : rem ≤ budget) (k : Nat),
      enter S h budget = .done outcome direct foot rem bound →
      ∃ bound' : rem + k ≤ budget + k,
        enter' S h (budget + k) =
          .done outcome direct foot (rem + k) bound') :
    ∀ (budget : Nat) (S : List RawHandle) (α : Type)
      (program : ReadM ds α) (outcome : Outcome α)
      (direct : List DirectObs) (foot : List RawHandle)
      (rem : Nat) (bound : rem ≤ budget) (k : Nat),
      runBody enter S program budget = .done outcome direct foot rem bound →
      ∃ bound' : rem + k ≤ budget + k,
        runBody enter' S program (budget + k) =
          .done outcome direct foot (rem + k) bound' := by
  intro budget
  induction budget using Nat.strongRecOn with
  | ind budget ih =>
    intro S α program outcome direct foot rem bound k done
    cases program with
    | pure value =>
      simp only [runBody, Res.done.injEq] at done
      rcases done with ⟨rfl, rfl, rfl, rfl⟩
      exact ⟨Nat.le_refl _, by simp [runBody]⟩
    | @read c h next =>
      cases budget with
      | zero => simp [runBody] at done
      | succ b =>
        cases he : enter S h b with
        | outOfFuel => simp [runBody, he] at done
        | done readOutcome readDirect readFoot readRem readBound =>
          obtain ⟨readBound', he'⟩ := enterMore c S h b readOutcome readDirect
            readFoot readRem readBound k he
          cases readOutcome with
          | fault err =>
            simp only [runBody, he, Res.done.injEq] at done
            rcases done with ⟨rfl, rfl, rfl, rfl⟩
            have hresult : ∃ bound' : readRem + k ≤ (b + k) + 1,
                runBody enter' S (.read h next) ((b + k) + 1) =
                  .done (.fault err) [.failed h.val err] readFoot (readRem + k) bound' := by
              exact ⟨Nat.le_trans readBound' (Nat.le_succ _), by simp [runBody, he']⟩
            have e : (b + k) + 1 = (b + 1) + k := by omega
            exact Eq.mp (congrArg (fun n => ∃ bound' : readRem + k ≤ n,
              runBody enter' S (.read h next) n =
                .done (.fault err) [.failed h.val err] readFoot (readRem + k) bound') e) hresult
          | ok value =>
            cases ht : runBody enter S (next value) readRem with
            | outOfFuel => simp [runBody, he, ht] at done
            | done tailOutcome tailDirect tailFoot tailRem tailBound =>
              simp only [runBody, he, ht, Res.done.injEq] at done
              rcases done with ⟨rfl, rfl, rfl, rfl⟩
              obtain ⟨tailBound', ht'⟩ := ih readRem
                (Nat.lt_of_le_of_lt readBound (Nat.lt_succ_self b))
                S α (next value) tailOutcome tailDirect tailFoot tailRem tailBound k ht
              have hresult : ∃ bound' : tailRem + k ≤ (b + k) + 1,
                  runBody enter' S (.read h next) ((b + k) + 1) =
                    .done tailOutcome (.saw (observe h value) :: tailDirect)
                      (readFoot ++ tailFoot) (tailRem + k) bound' := by
                exact ⟨Nat.le_trans tailBound' (Nat.le_trans readBound' (Nat.le_succ _)),
                  by simp [runBody, he', ht']⟩
              have e : (b + k) + 1 = (b + 1) + k := by omega
              exact Eq.mp (congrArg (fun n => ∃ bound' : tailRem + k ≤ n,
                runBody enter' S (.read h next) n =
                  .done tailOutcome (.saw (observe h value) :: tailDirect)
                    (readFoot ++ tailFoot) (tailRem + k) bound') e) hresult

theorem runNode_more (R : CheckedRegistry ds ep)
    (enter enter' : {c : DataCode} → List RawHandle → TypedHandle c →
      (budget : Nat) → Res (Val ds c) budget)
    (enterMore : ∀ (c : DataCode) (S : List RawHandle) (h : TypedHandle c)
      (budget : Nat) (outcome : Outcome (Val ds c)) (direct : List DirectObs)
      (foot : List RawHandle) (rem : Nat) (bound : rem ≤ budget) (k : Nat),
      enter S h budget = .done outcome direct foot rem bound →
      ∃ bound' : rem + k ≤ budget + k,
        enter' S h (budget + k) =
          .done outcome direct foot (rem + k) bound')
    (S : List RawHandle) (h : TypedHandle c) (data : NodeInstance ds)
    (budget : Nat) (outcome : Outcome (Val ds c))
    (direct : List DirectObs) (foot : List RawHandle)
    (rem : Nat) (bound : rem ≤ budget) (k : Nat)
    (done : runNode R enter S h data budget = .done outcome direct foot rem bound) :
    ∃ bound' : rem + k ≤ budget + k,
      runNode R enter' S h data (budget + k) =
        .done outcome direct foot (rem + k) bound' := by
  cases budget with
  | zero => simp [runNode] at done
  | succ b =>
    cases ha : activate R h data with
    | error err =>
      simp only [runNode, ha, Res.done.injEq] at done
      rcases done with ⟨rfl, rfl, rfl, rfl⟩
      have hresult : ∃ bound' : b + k ≤ (b + k) + 1,
          runNode R enter' S h data ((b + k) + 1) =
            .done (.fault (.activation h.val)) [] [] (b + k) bound' := by
        exact ⟨Nat.le_succ _, by simp [runNode, ha]⟩
      have e : (b + k) + 1 = (b + 1) + k := by omega
      exact Eq.mp (congrArg (fun n => ∃ bound' : b + k ≤ n,
        runNode R enter' S h data n =
          .done (.fault (.activation h.val)) [] [] (b + k) bound') e) hresult
    | ok body =>
      cases hr : runBody enter (h.val :: S) body b with
      | outOfFuel => simp [runNode, ha, hr] at done
      | done bodyOutcome bodyDirect bodyFoot bodyRem bodyBound =>
        simp only [runNode, ha, hr, Res.done.injEq] at done
        rcases done with ⟨rfl, rfl, rfl, rfl⟩
        obtain ⟨bodyBound', hr'⟩ := runBody_more enter enter' enterMore
          b (h.val :: S) (Val ds c) body bodyOutcome bodyDirect bodyFoot
          bodyRem bodyBound k hr
        have hresult : ∃ bound' : bodyRem + k ≤ (b + k) + 1,
            runNode R enter' S h data ((b + k) + 1) =
              .done bodyOutcome bodyDirect bodyFoot (bodyRem + k) bound' := by
          exact ⟨Nat.le_trans bodyBound' (Nat.le_succ _),
            by simp [runNode, ha, hr']⟩
        have e : (b + k) + 1 = (b + 1) + k := by omega
        exact Eq.mp (congrArg (fun n => ∃ bound' : bodyRem + k ≤ n,
          runNode R enter' S h data n =
            .done bodyOutcome bodyDirect bodyFoot (bodyRem + k) bound') e) hresult

/-- Both resources may grow independently. Completed outcome, direct observations,
    and footprint stay fixed; only unspent budget grows. -/
theorem valAt_more (g : Graph ds) (R : CheckedRegistry ds ep) :
    ∀ (depth : Nat) (S : List RawHandle) (c : DataCode)
      (h : TypedHandle c) (budget : Nat) (outcome : Outcome (Val ds c))
      (direct : List DirectObs) (foot : List RawHandle)
      (rem : Nat) (bound : rem ≤ budget) (extraDepth extraBudget : Nat),
      valAt g R depth S h budget = .done outcome direct foot rem bound →
      ∃ bound' : rem + extraBudget ≤ budget + extraBudget,
        valAt g R (depth + extraDepth) S h (budget + extraBudget) =
          .done outcome direct foot (rem + extraBudget) bound' := by
  intro depth
  induction depth using Nat.strongRecOn with
  | ind depth ih =>
    intro S c h budget outcome direct foot rem bound extraDepth extraBudget done
    unfold valAt at done
    split at done
    · rename_i seen
      cases done
      refine ⟨Nat.le_refl _, ?_⟩
      unfold valAt
      simp [seen]
    · rename_i fresh
      split at done
      · rename_i err bad
        cases done
        refine ⟨Nat.le_refl _, ?_⟩
        unfold valAt
        simp [fresh, bad]
      · rename_i good
        split at done
        · rename_i absent
          cases done
          refine ⟨Nat.le_refl _, ?_⟩
          unfold valAt
          simp [fresh, good, absent]
        · rename_i found
          cases done
          refine ⟨Nat.le_refl _, ?_⟩
          unfold valAt
          simp [fresh, good, found]
        · rename_i term found
          split at done
          · rename_i wellTyped
            cases done
            refine ⟨Nat.le_refl _, ?_⟩
            unfold valAt
            simp [fresh, good, found, wellTyped]
          · rename_i bad
            cases done
            refine ⟨Nat.le_refl _, ?_⟩
            unfold valAt
            simp [fresh, good, found, bad]
        · rename_i data found
          split at done
          · simp at done
          · rename_i d
            split at done
            · simp at done
            · rename_i nodeOutcome nodeDirect nodeFoot nodeRem nodeBound nodeRun
              cases done
              obtain ⟨nodeBound', nodeRun'⟩ := runNode_more R
                (fun S' h' b => valAt g R d S' h' b)
                (fun S' h' b => valAt g R (d + extraDepth) S' h' b)
                (by
                  intro c' S' h' budget' childOutcome childDirect childFoot
                    childRem childBound k childRun
                  exact ih d (by omega) S' c' h' budget' childOutcome
                    childDirect childFoot childRem childBound extraDepth k childRun)
                S h data budget outcome nodeDirect nodeFoot rem nodeBound
                extraBudget nodeRun
              refine ⟨nodeBound', ?_⟩
              have hd : (d + 1) + extraDepth = (d + extraDepth) + 1 := by omega
              rw [hd]
              unfold valAt
              simp [fresh, good, found, nodeRun']

theorem evalFuel_sound (g : Graph ds) (R : CheckedRegistry ds ep)
    (fuel : Nat) (h : TypedHandle c)
    (outcome : Outcome (Val ds c)) (direct : List DirectObs)
    (foot : List RawHandle) (rem : Nat) (bound : rem ≤ fuel)
    (done : evalFuel g R fuel h = .done outcome direct foot rem bound) :
    direct = [] ∧ ValOf g R [] h outcome foot :=
  valAt_sound g R fuel [] c h fuel outcome direct foot rem bound done

theorem evalBodyFuel_sound (g : Graph ds) (R : CheckedRegistry ds ep)
    (fuel : Nat) (S : List RawHandle) (program : ReadM ds α)
    (outcome : Outcome α) (direct : List DirectObs)
    (foot : List RawHandle) (rem : Nat) (bound : rem ≤ fuel)
    (done : evalBodyFuel g R fuel S program =
      .done outcome direct foot rem bound) :
    RunBody g R S program outcome direct foot := by
  apply runBody_sound g R (fun S' h b => valAt g R fuel S' h b)
  · intro c' S' h' budget' childOutcome childDirect childFoot childRem childBound childRun
    exact (valAt_sound g R fuel S' c' h' budget' childOutcome childDirect
      childFoot childRem childBound childRun).2
  · exact done

theorem evalFuel_complete (g : Graph ds) (R : CheckedRegistry ds ep)
    (h : TypedHandle c) (outcome : Outcome (Val ds c))
    (foot : List RawHandle) (ev : ValOf g R [] h outcome foot) :
    ∃ fuel : Nat, ∃ rem : Nat, ∃ bound : rem ≤ fuel,
      evalFuel g R fuel h = .done outcome [] foot rem bound := by
  obtain ⟨depth, cost, hc⟩ := ev_complete g R ev
  let fuel := cost + depth
  have hd : depth ≤ fuel := by omega
  obtain ⟨bound, done⟩ := hc fuel depth hd
  exact ⟨fuel, depth, bound, done⟩

theorem evalBodyFuel_complete (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (program : ReadM ds α) (outcome : Outcome α)
    (direct : List DirectObs) (foot : List RawHandle)
    (ev : RunBody g R S program outcome direct foot) :
    ∃ fuel : Nat, ∃ rem : Nat, ∃ bound : rem ≤ fuel,
      evalBodyFuel g R fuel S program = .done outcome direct foot rem bound := by
  obtain ⟨depth, cost, hc⟩ := ev_complete g R ev
  let fuel := cost + depth
  have hd : depth ≤ fuel := by omega
  obtain ⟨bound, done⟩ := hc fuel depth hd
  exact ⟨fuel, depth, bound, done⟩

theorem evalFuel_monotone (g : Graph ds) (R : CheckedRegistry ds ep)
    (fuel extra : Nat) (h : TypedHandle c)
    (outcome : Outcome (Val ds c)) (direct : List DirectObs)
    (foot : List RawHandle) (rem : Nat) (bound : rem ≤ fuel)
    (done : evalFuel g R fuel h = .done outcome direct foot rem bound) :
    ∃ bound' : rem + extra ≤ fuel + extra,
      evalFuel g R (fuel + extra) h =
        .done outcome direct foot (rem + extra) bound' :=
  valAt_more g R fuel [] c h fuel outcome direct foot rem bound extra extra done

theorem evalBodyFuel_monotone (g : Graph ds) (R : CheckedRegistry ds ep)
    (fuel extra : Nat) (S : List RawHandle) (program : ReadM ds α)
    (outcome : Outcome α) (direct : List DirectObs)
    (foot : List RawHandle) (rem : Nat) (bound : rem ≤ fuel)
    (done : evalBodyFuel g R fuel S program =
      .done outcome direct foot rem bound) :
    ∃ bound' : rem + extra ≤ fuel + extra,
      evalBodyFuel g R (fuel + extra) S program =
        .done outcome direct foot (rem + extra) bound' := by
  apply runBody_more
    (fun S' h' b => valAt g R fuel S' h' b)
    (fun S' h' b => valAt g R (fuel + extra) S' h' b)
  · intro c' S' h' budget' childOutcome childDirect childFoot childRem childBound k childRun
    exact valAt_more g R fuel S' c' h' budget' childOutcome childDirect
      childFoot childRem childBound extra k childRun
  · exact done

end Lakeport.Signals
