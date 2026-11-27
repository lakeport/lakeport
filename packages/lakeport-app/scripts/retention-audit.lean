import Lean
import AppSchema
import Lakeport.App.Driver
import RowWitnesses
/- Tooling only: inspect kernel environment constructor field types, not source
   spelling or universe levels. Schema/ViewPlan/registries/TxnM/ReadM are static
   or transient and deliberately never admitted by the retained whitelist. -/
open Lean Meta Elab Command Term
namespace RetentionAudit
private def primitives : List Name := [``Nat, ``Int, ``Bool, ``String, ``UInt8, ``Unit]
private def approved : List Name := [
  ``List, ``Option, ``Prod, ``Sum, ``Subtype,
  ``Lakeport.Signals.DataCode, ``Lakeport.Signals.Term, ``Lakeport.Signals.RawHandle,
  ``Lakeport.Signals.Authority, ``Lakeport.Signals.NodeInstance,
  ``Lakeport.App.GraphEpoch, ``Lakeport.App.ModuleEpoch, ``Lakeport.App.TxnId,
  ``Lakeport.App.CommitId, ``Lakeport.App.Recipe, ``Lakeport.App.Binding,
  ``Lakeport.App.IdentityTable, ``Lakeport.App.Canonical, ``Lakeport.App.Staged,
  ``Lakeport.App.SubKey, ``Lakeport.App.SubDecl, ``Lakeport.App.SubRecord,
  ``Lakeport.App.SubTable, ``Lakeport.App.ObserverValue, ``Lakeport.App.ObserverState,
  ``Lakeport.App.SubjectDesc, ``Lakeport.App.DomainDiagnostic,
  ``Lakeport.App.DeclarationDiagnostic, ``Lakeport.App.AbortCategory,
  ``Lakeport.App.ExternalAbort, ``Lakeport.App.TxnRef,
  ``Lakeport.App.Aggregate, ``Lakeport.App.Report, ``Lakeport.App.Disposition,
  ``Lakeport.Prepared, ``Lakeport.App.Proposal, ``Lakeport.App.AcceptedKind,
  ``ViewApi.View, ``ViewApi.ChildAddress, ``ViewApi.Identity,
  ``ViewApi.ElementProps, ``ViewApi.ElementContent, ``ViewApi.ElementInput,
  ``ViewApi.ContainerTag, ``ViewApi.TextTag, ``ViewApi.InputMode, ``ViewApi.InputType,
  ``ViewApi.SelectionDirection, ``ViewApi.SelectionRange, ``ViewApi.CompositionState,
  ``ViewApi.ImageProps, ``ViewApi.ImageFit, ``ViewApi.ImageLoading, ``ViewApi.ImageDecoding,
  ``ViewApi.SvgProps, ``ViewApi.SvgKind, ``ViewApi.SvgAttribute,
  ``ViewApi.NativeViewProps, ``ViewApi.NativeValue, ``ViewApi.NativeArray, ``ViewApi.NativeObject,
  ``ViewApi.LinkProps, ``ViewApi.LinkTarget, ``ViewApi.SelectProps, ``ViewApi.OptionProps,
  ``ViewApi.OptGroupProps, ``ViewApi.LabelProps, ``ViewApi.FormProps, ``ViewApi.DialogProps,
  ``ViewApi.ElementBindings, ``ViewApi.ElementBinding, ``ViewApi.ElementEventKind,
  ``ViewApi.EventBindingPolicy, ``ViewApi.EventPropagationPolicy, ``ViewApi.EventPhase,
  ``ViewApi.RouterProps, ``ViewApi.FlipProps, ``ViewApi.AnimationEasing,
  ``ViewApi.Presentation, ``ViewApi.DragSourceId, ``ViewApi.DropZoneId,
  ``ViewApi.A11yProps, ``ViewApi.AriaRole, ``ViewApi.AriaTriState, ``ViewApi.AriaLive,
  ``ViewApi.AriaCurrent, ``ViewApi.FocusCommand, ``ViewApi.NodeRef, ``ViewApi.LifecycleHooks,
  ``ViewApi.KeyedChildren, ``ViewApi.CheckedView, ``Lakeport.App.PreparedView, ``Lakeport.App.SettledCandidate]

/-- Recursion is tooling recursion over an elaborated finite environment graph.
    Constructor parameters are instantiated with concrete retained field types;
    a visited fully-applied type prevents recursive Term/List/View loops. -/
private def inspect : Nat → Expr → List Expr → List Name → MetaM Unit
  | 0, _, _, _ => throwError "RETENTION_AUDIT_EXHAUSTED"
  | fuel + 1, type, seen, extra => do
    if ← isProp type then return
    let type ← whnf type
    if type.isForall then throwError "RETENTION_FORBIDDEN_FUNCTION: {type}"
    if seen.contains type then return
    let .const name levels := type.getAppFn | throwError "RETENTION_UNAPPROVED_TYPE: {type}"
    if primitives.contains name then return
    unless (approved ++ extra).contains name do throwError "RETENTION_UNAPPROVED_TYPE: {name}"
    let info ← getConstInfoInduct name
    let args := type.getAppArgs
    if args.size < info.numParams then throwError "RETENTION_UNSATURATED_TYPE: {type}"
    for ctor in info.ctors do
      let ci ← getConstInfoCtor ctor
      let specialized ← instantiateForall (ci.type.instantiateLevelParams ci.levelParams levels) (args.extract 0 info.numParams)
      forallTelescopeReducing specialized fun fields _ => do
        for field in fields do
          let ft ← inferType field
          unless ← isProp ft do
            let fieldInfo := (← getLCtx).get! field.fvarId!
            logInfo m!"RETENTION_FIELD: {ctor}.{fieldInfo.userName}: {ft}"
            inspect fuel ft (type :: seen) extra

elab "retention_check " t:term : command => liftTermElabM do
  let type ← elabType t
  inspect 100 type [] []
  logInfo m!"RETENTION_PASS: {t.raw.reprint.getD ""}"

structure Positive where
  route : Lakeport.Signals.Term
  view : ViewApi.View Lakeport.Signals.Term Lakeport.Signals.Term
structure Forbidden where
  hidden : Nat → Nat
structure DomainSidecar (Domain : Type) where
  decoded : Domain
structure RouteSidecar where
  view : ViewApi.View (Nat → Nat) Lakeport.Signals.Term

run_elab do
  inspect 100 (mkConst ``Positive) [] [``Positive]
  logInfo "RETENTION_FIXTURE_PASS"
  try
    inspect 100 (mkConst ``Forbidden) [] [``Forbidden]
    throwError "RETENTION_CANARY_WRONGLY_ACCEPTED"
  catch error =>
    let message ← error.toMessageData.toString
    unless message.startsWith "RETENTION_FORBIDDEN_FUNCTION:" do throwError "unexpected canary diagnostic: {message}"
    logInfo "RETENTION_CLOSURE_CANARY_REJECTED"
  try
    inspect 100 (mkApp (mkConst ``DomainSidecar) (← mkArrow (mkConst ``Nat) (mkConst ``Nat))) [] [``DomainSidecar]
    throwError "RETENTION_GENERIC_CANARY_WRONGLY_ACCEPTED"
  catch error =>
    let message ← error.toMessageData.toString
    unless message.startsWith "RETENTION_FORBIDDEN_FUNCTION:" do throwError "unexpected domain canary diagnostic: {message}"
    logInfo "RETENTION_DOMAIN_CANARY_REJECTED"
  try
    inspect 100 (mkConst ``RouteSidecar) [] [``RouteSidecar]
    throwError "RETENTION_ROUTE_CANARY_WRONGLY_ACCEPTED"
  catch error =>
    let message ← error.toMessageData.toString
    unless message.startsWith "RETENTION_FORBIDDEN_FUNCTION:" do throwError "unexpected route canary diagnostic: {message}"
    logInfo "RETENTION_ROUTE_CANARY_REJECTED"


retention_check Lakeport.App.Canonical ReactiveApp.schema
retention_check Lakeport.App.IdentityTable []
retention_check Lakeport.App.Recipe []
retention_check Lakeport.Signals.NodeInstance []
retention_check Lakeport.App.SubKey
retention_check Lakeport.App.SubDecl
retention_check Lakeport.App.SubRecord
retention_check Lakeport.App.SubTable
retention_check Lakeport.App.ObserverState
retention_check Lakeport.App.ObserverValue
retention_check Lakeport.App.Staged ReactiveApp.schema
retention_check Lakeport.App.TxnRef []
retention_check ViewApi.View Lakeport.Signals.Term Lakeport.Signals.Term
end RetentionAudit

retention_check Lakeport.App.Aggregate ReactiveApp.Rows.runtime
retention_check Lakeport.App.Report ReactiveApp.Rows.runtime
retention_check Lakeport.Prepared (Lakeport.App.Aggregate ReactiveApp.Rows.runtime) Lakeport.Signals.Term
retention_check Lakeport.App.ExternalAbort

retention_check Lakeport.App.SettledCandidate ReactiveApp.Rows.viewPlan 128
retention_check Lakeport.App.PreparedView ReactiveApp.Rows.viewPlan ReactiveApp.Rows.initialCanonical 128

namespace RetentionAudit
run_elab do
  let schema ← elabTerm (← `(ReactiveApp.Rows.schema)) none
  let plan ← elabTerm (← `(ReactiveApp.Rows.runtime)) none
  let aggregateType := mkAppN (mkConst ``Lakeport.App.Aggregate) #[schema,plan]
  withLocalDeclD `retentionOld aggregateType fun old => do
    let proposal := mkAppN (mkConst ``Lakeport.App.Proposal) #[schema,plan,old]
    inspect 100 proposal [] []
  logInfo "RETENTION_PASS: Lakeport.App.Proposal ReactiveApp.Rows.schema ReactiveApp.Rows.runtime <arbitrary Aggregate>"

end RetentionAudit
