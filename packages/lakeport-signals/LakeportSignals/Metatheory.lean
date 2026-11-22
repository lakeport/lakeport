import LakeportSignals.Semantics

namespace Lakeport.Signals

/-- Every requested value and finite free-read body has one semantic outcome,
    including explicit faults for all failed admission and source cases. -/
private theorem total_at (g : Graph ds) (R : CheckedRegistry ds ep) (n : Nat) :
    ∀ S, g.remaining S = n →
      (∀ (c : DataCode) (h : TypedHandle c),
        ∃ outcome footprint, ValOf g R S h outcome footprint) ∧
      (∀ (α : Type) (p : ReadM ds α),
        ∃ outcome direct footprint, RunBody g R S p outcome direct footprint) := by
  induction n using Nat.strongRecOn with
  | ind n ih =>
    intro S hn
    have values : ∀ (c : DataCode) (h : TypedHandle c),
        ∃ outcome footprint, ValOf g R S h outcome footprint := by
      intro c h
      by_cases seen : h.val ∈ S
      · exact ⟨.fault (.cycle h.val), [h.val], .val_cycle h seen⟩
      · cases hr : resolve g.authority h.val c with
        | error err =>
          exact ⟨.fault (.resolution h.val err), [h.val], .val_resolution h seen hr⟩
        | ok resolved =>
          cases resolved
          cases hf : g.lookup h.val with
          | none => exact ⟨.fault (.missing h.val), [h.val], .val_missing h seen hr hf⟩
          | some cell =>
            cases cell with
            | source value =>
              cases value with
              | none =>
                exact ⟨.fault (.unavailable h.val), [h.val], .val_unavailable h seen hr hf⟩
              | some t =>
                by_cases hw : WT ds c t
                · exact ⟨.ok ⟨t, hw⟩, [h.val], .val_source h t seen hr hf hw⟩
                · exact ⟨.fault (.illTyped h.val), [h.val], .val_illTyped h t seen hr hf hw⟩
            | node data =>
              cases ha : activate R h data with
              | error err =>
                have reject : ¬ ∃ body, Activates R h data body := by
                  rintro ⟨body, admits⟩
                  rw [activate_complete R h data body admits] at ha
                  cases ha
                exact ⟨.fault (.activation h.val), h.val :: [],
                  .val_node h data _ [] [] seen hr hf (.node_reject h data reject)⟩
              | ok body =>
                have small : g.remaining (h.val :: S) < n := by
                  simpa [hn] using g.remaining_lt h (.node data) hf seen
                obtain ⟨outcome, direct, footprint, run⟩ :=
                  (ih _ small (h.val :: S) rfl).2 _ body
                exact ⟨outcome, h.val :: footprint,
                  .val_node h data outcome direct footprint seen hr hf
                    (.node_run h data body outcome direct footprint
                      (activate_sound R h data body ha) run)⟩
    have bodies : ∀ (α : Type) (p : ReadM ds α),
        ∃ outcome direct footprint, RunBody g R S p outcome direct footprint := by
      intro α p
      induction p with
      | pure value => exact ⟨.ok value, [], [], .body_pure value⟩
      | @read c h next ihp =>
        obtain ⟨readOutcome, readFoot, read⟩ := values c h
        cases readOutcome with
        | fault err =>
          exact ⟨.fault err, [.failed h.val err], readFoot,
            .body_read_fault h next err readFoot read⟩
        | ok value =>
          obtain ⟨outcome, direct, tailFoot, tail⟩ := ihp value
          exact ⟨outcome, .saw (observe h value) :: direct, readFoot ++ tailFoot,
            .body_read_ok h next value outcome direct readFoot tailFoot read tail⟩
    exact ⟨values, bodies⟩

theorem val_total (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (h : TypedHandle c) :
    ∃ outcome footprint, ValOf g R S h outcome footprint :=
  (total_at g R (g.remaining S) S rfl).1 c h

theorem body_total (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (p : ReadM ds α) :
    ∃ outcome direct footprint, RunBody g R S p outcome direct footprint :=
  (total_at g R (g.remaining S) S rfl).2 α p

theorem node_total (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (h : TypedHandle c) (data : NodeInstance ds) :
    ∃ outcome direct footprint, EvNode g R S h data outcome direct footprint := by
  cases ha : activate R h data with
  | error err =>
    have reject : ¬ ∃ body, Activates R h data body := by
      rintro ⟨body, admits⟩
      rw [activate_complete R h data body admits] at ha
      cases ha
    exact ⟨.fault (.activation h.val), [], [], .node_reject h data reject⟩
  | ok body =>
    obtain ⟨outcome, direct, footprint, run⟩ := body_total g R (h.val :: S) body
    exact ⟨outcome, direct, footprint,
      .node_run h data body outcome direct footprint
        (activate_sound R h data body ha) run⟩

/-- Determinacy is stated over the common input of each judgment variant. -/
private def Determinate (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) : Judg ds → Prop
  | .val h outcome footprint =>
      ∀ outcome' footprint', ValOf g R S h outcome' footprint' →
        outcome = outcome' ∧ footprint = footprint'
  | .node h data outcome direct footprint =>
      ∀ outcome' direct' footprint', EvNode g R S h data outcome' direct' footprint' →
        outcome = outcome' ∧ direct = direct' ∧ footprint = footprint'
  | .body program outcome direct footprint =>
      ∀ outcome' direct' footprint', RunBody g R S program outcome' direct' footprint' →
        outcome = outcome' ∧ direct = direct' ∧ footprint = footprint'

private theorem ev_determinate (g : Graph ds) (R : CheckedRegistry ds ep)
    {S : List RawHandle} {j : Judg ds} (ev : Ev g R S j) :
    Determinate g R S j := by
  induction ev with
  | val_cycle h seen =>
    intro outcome' footprint' other
    cases other <;> simp_all
  | val_resolution h fresh bad =>
    intro outcome' footprint' other
    cases other <;> simp_all
  | val_missing h fresh good absent =>
    intro outcome' footprint' other
    cases other <;> simp_all
  | val_unavailable h fresh good found =>
    intro outcome' footprint' other
    cases other <;> simp_all
  | val_source h t fresh good found wellTyped =>
    intro outcome' footprint' other
    cases other <;> simp_all
  | val_illTyped h t fresh good found bad =>
    intro outcome' footprint' other
    cases other <;> simp_all
    subst_vars
    exact bad ‹WT ds _ _›
  | val_node h data outcome direct footprint fresh good found run ih =>
    intro outcome' footprint' other
    cases other <;> simp_all
    exact ⟨(ih _ _ _ ‹Ev g R _ (.node h data outcome' _ _)›).1,
      (ih _ _ _ ‹Ev g R _ (.node h data outcome' _ _)›).2.2⟩
  | node_reject h data rejected =>
    intro outcome' direct' footprint' other
    cases other <;> simp_all
  | node_run h data body outcome direct footprint activated run ih =>
    intro outcome' direct' footprint' other
    cases other with
    | node_reject _ _ rejected => exact (rejected ⟨body, activated⟩).elim
    | node_run _ _ body' _ _ _ activated' run' =>
      have same := activates_unique R h data body body' activated activated'
      subst body'
      exact ih _ _ _ run'
  | body_pure value =>
    intro outcome' direct' footprint' other
    cases other <;> simp_all
  | body_read_ok h next value outcome direct readFoot tailFoot read tail ihr iht =>
    intro outcome' direct' footprint' other
    cases other <;> simp_all
    · have same := ihr _ _ ‹Ev g R _ (.val h (.ok _) _)›
      cases same.1
      have tailSame := iht _ _ _ ‹Ev g R _ (.body (next value) outcome' _ _)›
      simp [same.2, tailSame.1, tailSame.2.1, tailSame.2.2]
    · have same := ihr _ _ ‹Ev g R _ (.val h (.fault _) _)›
      cases same.1
  | body_read_fault h next error readFoot read ihr =>
    intro outcome' direct' footprint' other
    cases other <;> simp_all
    · have same := ihr _ _ ‹Ev g R _ (.val h (.ok _) _)›
      cases same.1
    · have same := ihr _ _ ‹Ev g R _ (.val h (.fault _) _)›
      exact ⟨Outcome.fault.inj same.1, same.2⟩

theorem val_functional (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (h : TypedHandle c)
    (first : ValOf g R S h outcome₁ footprint₁)
    (second : ValOf g R S h outcome₂ footprint₂) :
    outcome₁ = outcome₂ ∧ footprint₁ = footprint₂ :=
  ev_determinate g R first outcome₂ footprint₂ second

theorem node_functional (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (h : TypedHandle c) (data : NodeInstance ds)
    (first : EvNode g R S h data outcome₁ direct₁ footprint₁)
    (second : EvNode g R S h data outcome₂ direct₂ footprint₂) :
    outcome₁ = outcome₂ ∧ direct₁ = direct₂ ∧ footprint₁ = footprint₂ :=
  ev_determinate g R first outcome₂ direct₂ footprint₂ second

theorem body_functional (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (p : ReadM ds α)
    (first : RunBody g R S p outcome₁ direct₁ footprint₁)
    (second : RunBody g R S p outcome₂ direct₂ footprint₂) :
    outcome₁ = outcome₂ ∧ direct₁ = direct₂ ∧ footprint₁ = footprint₂ :=
  ev_determinate g R first outcome₂ direct₂ footprint₂ second

private def Successful : Judg ds → Prop
  | .val _ (.ok _) _ => True
  | .node _ _ (.ok _) _ _ => True
  | .body _ (.ok _) _ _ => True
  | _ => False

private theorem ev_success_weaken (g : Graph ds) (R : CheckedRegistry ds ep)
    {S : List RawHandle} {j : Judg ds} (ev : Ev g R S j) :
    ∀ T, (∀ h, h ∈ T → h ∈ S) → Successful j → Ev g R T j := by
  induction ev with
  | val_cycle h seen =>
    intro T subset success
    simp [Successful] at success
  | val_resolution h fresh bad =>
    intro T subset success
    simp [Successful] at success
  | val_missing h fresh good absent =>
    intro T subset success
    simp [Successful] at success
  | val_unavailable h fresh good found =>
    intro T subset success
    simp [Successful] at success
  | val_source h t fresh good found wellTyped =>
    intro T subset success
    exact .val_source h t (fun ht => fresh (subset h.val ht)) good found wellTyped
  | val_illTyped h t fresh good found bad =>
    intro T subset success
    simp [Successful] at success
  | val_node h data outcome direct footprint fresh good found run ih =>
    intro T subset success
    cases outcome with
    | fault err => simp [Successful] at success
    | ok value =>
      exact .val_node h data (.ok value) direct footprint
        (fun ht => fresh (subset h.val ht)) good found (ih T subset trivial)
  | node_reject h data rejected =>
    intro T subset success
    simp [Successful] at success
  | node_run h data body outcome direct footprint activated run ih =>
    intro T subset success
    cases outcome with
    | fault err => simp [Successful] at success
    | ok value =>
      apply Ev.node_run h data body (.ok value) direct footprint activated
      apply ih (h.val :: T)
      · intro x hx
        rcases List.mem_cons.mp hx with rfl | hx
        · simp
        · exact List.mem_cons_of_mem _ (subset x hx)
      · trivial
  | body_pure value =>
    intro T subset success
    exact .body_pure value
  | body_read_ok h next value outcome direct readFoot tailFoot read tail ihr iht =>
    intro T subset success
    cases outcome with
    | fault err => simp [Successful] at success
    | ok result =>
      exact .body_read_ok h next value (.ok result) direct readFoot tailFoot
        (ihr T subset trivial) (iht T subset trivial)
  | body_read_fault h next error readFoot read ihr =>
    intro T subset success
    simp [Successful] at success

theorem val_success_weaken (g : Graph ds) (R : CheckedRegistry ds ep)
    (S T : List RawHandle) (h : TypedHandle c) (value : Val ds c)
    (footprint : List RawHandle)
    (ev : ValOf g R S h (.ok value) footprint)
    (subset : ∀ x, x ∈ T → x ∈ S) :
    ValOf g R T h (.ok value) footprint :=
  ev_success_weaken g R ev T subset trivial

theorem body_success_weaken (g : Graph ds) (R : CheckedRegistry ds ep)
    (S T : List RawHandle) (p : ReadM ds α) (value : α)
    (direct : List DirectObs) (footprint : List RawHandle)
    (ev : RunBody g R S p (.ok value) direct footprint)
    (subset : ∀ x, x ∈ T → x ∈ S) :
    RunBody g R T p (.ok value) direct footprint :=
  ev_success_weaken g R ev T subset trivial

/-- A derivation is unchanged when both lookup and authority resolution agree at
    every demanded handle. The registry is fixed. -/
theorem ev_frame (g g' : Graph ds) (R : CheckedRegistry ds ep)
    {S : List RawHandle} {j : Judg ds}
    (ev : Ev g R S j) (frame : FrameOn g g' R (match j with
      | .val _ _ footprint => footprint
      | .node _ _ _ _ footprint => footprint
      | .body _ _ _ footprint => footprint)) : Ev g' R S j := by
  induction ev with
  | val_cycle h seen => exact .val_cycle h seen
  | val_resolution h fresh bad =>
    have hh := frame h.val (by simp)
    exact .val_resolution h fresh (hh.2 _ ▸ bad)
  | val_missing h fresh good absent =>
    have hh := frame h.val (by simp)
    exact .val_missing h fresh (hh.2 _ ▸ good) (hh.1 ▸ absent)
  | val_unavailable h fresh good found =>
    have hh := frame h.val (by simp)
    exact .val_unavailable h fresh (hh.2 _ ▸ good) (hh.1 ▸ found)
  | val_source h t fresh good found typed =>
    have hh := frame h.val (by simp)
    exact .val_source h t fresh (hh.2 _ ▸ good) (hh.1 ▸ found) typed
  | val_illTyped h t fresh good found bad =>
    have hh := frame h.val (by simp)
    exact .val_illTyped h t fresh (hh.2 _ ▸ good) (hh.1 ▸ found) bad
  | val_node h data outcome direct footprint fresh good found run ih =>
    have hh := frame h.val (by simp)
    apply Ev.val_node h data outcome direct footprint fresh (hh.2 _ ▸ good) (hh.1 ▸ found)
    exact ih (fun x hx => frame x (List.mem_cons_of_mem _ hx))
  | node_reject h data rejected => exact .node_reject h data rejected
  | node_run h data body outcome direct footprint activated run ih =>
    exact .node_run h data body outcome direct footprint activated (ih frame)
  | body_pure value => exact .body_pure value
  | body_read_ok h next value outcome direct readFoot tailFoot read tail ihr iht =>
    apply Ev.body_read_ok h next value outcome direct readFoot tailFoot
    · exact ihr (fun x hx => frame x (List.mem_append_left _ hx))
    · exact iht (fun x hx => frame x (List.mem_append_right _ hx))
  | body_read_fault h next error readFoot read ihr =>
    exact .body_read_fault h next error readFoot (ihr frame)

theorem val_frame (g g' : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (h : TypedHandle c)
    (outcome : Outcome (Val ds c)) (footprint : List RawHandle)
    (ev : ValOf g R S h outcome footprint)
    (frame : FrameOn g g' R footprint) :
    ValOf g' R S h outcome footprint :=
  ev_frame g g' R ev frame

theorem body_frame (g g' : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (p : ReadM ds α)
    (outcome : Outcome α) (direct : List DirectObs)
    (footprint : List RawHandle)
    (ev : RunBody g R S p outcome direct footprint)
    (frame : FrameOn g g' R footprint) :
    RunBody g' R S p outcome direct footprint :=
  ev_frame g g' R ev frame

/-- Choice selects the unique successful value when the total reference
    relation succeeds. A semantic fault appears as an unavailable snapshot cell. -/
noncomputable def coherentSnapshot (g : Graph ds) (R : CheckedRegistry ds ep) : Snapshot ds :=
  fun {_c} h =>
    match Classical.choose (val_total g R [] h) with
    | .ok value => some value
    | .fault _ => none

theorem coherentSnapshot_iff (g : Graph ds) (R : CheckedRegistry ds ep)
    (h : TypedHandle c) (value : Val ds c) :
    coherentSnapshot g R h = some value ↔
      ∃ footprint, ValOf g R [] h (.ok value) footprint := by
  unfold coherentSnapshot
  let total := val_total g R [] h
  obtain ⟨footprint, picked⟩ := Classical.choose_spec total
  cases ho : Classical.choose total with
  | ok selected =>
    rw [ho] at picked
    constructor
    · intro hs
      have same : selected = value := Option.some.inj hs
      subst value
      exact ⟨footprint, picked⟩
    · rintro ⟨otherFootprint, other⟩
      have same := (val_functional g R [] h picked other).1
      exact congrArg some (Outcome.ok.inj same)
  | fault err =>
    rw [ho] at picked
    constructor
    · intro hs
      cases hs
    · rintro ⟨otherFootprint, other⟩
      have same := (val_functional g R [] h picked other).1
      cases same

def CoherentSnapshot (g : Graph ds) (R : CheckedRegistry ds ep)
    (snapshot : Snapshot ds) : Prop :=
  ∀ (c : DataCode) (h : TypedHandle c) (value : Val ds c),
    snapshot h = some value ↔
      ∃ footprint, ValOf g R [] h (.ok value) footprint

theorem coherent_snapshot_exists (g : Graph ds) (R : CheckedRegistry ds ep) :
    ∃ snapshot : Snapshot ds, CoherentSnapshot g R snapshot :=
  ⟨coherentSnapshot g R, fun _ h value => coherentSnapshot_iff g R h value⟩

def successfulObservations : List DirectObs → List Observation
  | [] => []
  | .saw observation :: rest => observation :: successfulObservations rest
  | .failed _ _ :: rest => successfulObservations rest

private def HasCoherentRun (g : Graph ds) (R : CheckedRegistry ds ep) :
    Judg ds → Prop
  | .body p (.ok result) direct _ =>
      Run (coherentSnapshot g R) p (successfulObservations direct) result
  | _ => True

private theorem ev_coherent_run (g : Graph ds) (R : CheckedRegistry ds ep)
    {S : List RawHandle} {j : Judg ds} (ev : Ev g R S j) :
    HasCoherentRun g R j := by
  induction ev with
  | body_pure value => exact .pure
  | body_read_ok h next value outcome direct readFoot tailFoot read tail ihr iht =>
    cases outcome with
    | fault err => trivial
    | ok result =>
      apply Run.read
      · apply (coherentSnapshot_iff g R h value).mpr
        exact ⟨readFoot,
          val_success_weaken g R _ [] h value readFoot read (by simp)⟩
      · exact iht
  | val_cycle => trivial
  | val_resolution => trivial
  | val_missing => trivial
  | val_unavailable => trivial
  | val_source => trivial
  | val_illTyped => trivial
  | val_node => trivial
  | node_reject => trivial
  | node_run => trivial
  | body_read_fault => trivial

theorem body_coherent_run (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (p : ReadM ds α) (result : α)
    (direct : List DirectObs) (footprint : List RawHandle)
    (ev : RunBody g R S p (.ok result) direct footprint) :
    Run (coherentSnapshot g R) p (successfulObservations direct) result :=
  ev_coherent_run g R ev

theorem body_coherent_replay (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (p : ReadM ds α) (result : α)
    (direct : List DirectObs) (footprint : List RawHandle)
    (ev : RunBody g R S p (.ok result) direct footprint) :
    replay (coherentSnapshot g R) p =
      .ok (result, successfulObservations direct) :=
  run_exact _ _ _ _ (body_coherent_run g R S p result direct footprint ev)

private def OnlySaw : Judg ds → Prop
  | .body _ (.ok _) direct _ =>
      ∀ entry ∈ direct, ∃ observation, entry = .saw observation
  | _ => True

private theorem ev_only_saw (g : Graph ds) (R : CheckedRegistry ds ep)
    {S : List RawHandle} {j : Judg ds} (ev : Ev g R S j) : OnlySaw j := by
  induction ev with
  | body_pure value => simp [OnlySaw]
  | body_read_ok h next value outcome direct readFoot tailFoot read tail ihr iht =>
    cases outcome with
    | fault err => trivial
    | ok result =>
      intro entry member
      rcases List.mem_cons.mp member with rfl | member
      · exact ⟨observe h value, rfl⟩
      · exact iht entry member
  | val_cycle => trivial
  | val_resolution => trivial
  | val_missing => trivial
  | val_unavailable => trivial
  | val_source => trivial
  | val_illTyped => trivial
  | val_node => trivial
  | node_reject => trivial
  | node_run => trivial
  | body_read_fault => trivial

theorem body_success_only_saw (g : Graph ds) (R : CheckedRegistry ds ep)
    (S : List RawHandle) (p : ReadM ds α) (result : α)
    (direct : List DirectObs) (footprint : List RawHandle)
    (ev : RunBody g R S p (.ok result) direct footprint) :
    ∀ entry ∈ direct, ∃ observation, entry = .saw observation :=
  ev_only_saw g R ev

private def NoActivationFault (g : Graph ds) : Judg ds → Prop
  | .val _ (.fault (.activation _)) _ => False
  | .node h data (.fault (.activation _)) _ _ =>
      g.lookup h.val = some (.node data) → False
  | .body _ (.fault (.activation _)) _ _ => False
  | _ => True

private theorem ev_no_activation_fault (g : Graph ds) (R : CheckedRegistry ds ep)
    (active : ActivatedGraph g R)
    {S : List RawHandle} {j : Judg ds} (ev : Ev g R S j) :
    NoActivationFault g j := by
  induction ev with
  | val_cycle => trivial
  | val_resolution => trivial
  | val_missing => trivial
  | val_unavailable => trivial
  | val_source => trivial
  | val_illTyped => trivial
  | val_node h data outcome direct footprint fresh good found run ih =>
    cases outcome with
    | ok value => trivial
    | fault err =>
      cases err <;> try trivial
  | node_reject h data rejected =>
    intro found
    obtain ⟨body, admits⟩ := active.2 _ h data found
    exact rejected ⟨body, admits⟩
  | node_run h data body outcome direct footprint activated run ih =>
    cases outcome with
    | ok value => trivial
    | fault err =>
      cases err <;> try trivial
  | body_pure => trivial
  | body_read_ok h next value outcome direct readFoot tailFoot read tail ihr iht =>
    cases outcome with
    | ok value => trivial
    | fault err =>
      cases err <;> try trivial
  | body_read_fault h next error readFoot read ihr =>
    cases error <;> try trivial

theorem val_no_activation_fault (g : Graph ds) (R : CheckedRegistry ds ep)
    (active : ActivatedGraph g R) (S : List RawHandle) (h : TypedHandle c)
    (footprint : List RawHandle) :
    ¬ ValOf g R S h (.fault (.activation faultHandle)) footprint := by
  intro ev
  exact ev_no_activation_fault g R active ev

theorem body_no_activation_fault (g : Graph ds) (R : CheckedRegistry ds ep)
    (active : ActivatedGraph g R) (S : List RawHandle) (p : ReadM ds α)
    (direct : List DirectObs) (footprint : List RawHandle) :
    ¬ RunBody g R S p (.fault (.activation faultHandle)) direct footprint := by
  intro ev
  exact ev_no_activation_fault g R active ev

end Lakeport.Signals
