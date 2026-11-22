import Domain.BenchState
import Domain.BenchLaws
import Domain.Hmr
import LakeportStyle.App

/-!
# `App` — Lakeport Benchmark Conformance Fixture

Real `.lp` TSX + compiled Lean Wasm application exposing the stable DOM probe
selectors and IDs (`id="bench-input"`, `id="bench-scroll"`, `data-bench-*`)
expected by `tools/benchmarks/run-benchmark.mjs` so real Lakeport HMR and build
benchmarks can run without invasive edits to production example apps.
-/
namespace App
open Lakeport.Signals LakeportStyle Domain.BenchState

abbrev V := StyledView BenchEvent BenchField

def view (s : BenchState) : V :=
  <main class="bench-shell" data-bench-root="true">
    <div class="bench-header">
      <span data-bench-view-marker="true">LP_BENCH_VIEW_MARKER:initial</span>
      <span data-bench-logic-tag="true">{benchLogicTag}</span>
      <span data-bench-step-delta="true">{toString benchStepDelta}</span>
    </div>
    <div class="bench-header">
      <button class="bench-btn" id="bench-inc" data-bench-inc="true" onClick={.inc}>Increment</button>
      <span data-bench-state="true">{toString s.count}</span>
    </div>
    <input class="bench-input" id="bench-input" data-bench-id="bench-input"
           label="Benchmark draft" placeholder="Benchmark draft"
           value={s.draft} field={.draft} />
    <div class="bench-scroll" id="bench-scroll" data-bench-id="bench-scroll">
      <div class="bench-scroll-inner">Scrollable benchmark probe region</div>
    </div>
    <div class="bench-probe" data-bench-style-probe="true">Style probe</div>
  </main>

def app : StyledApp BenchState Empty BenchEvent BenchField Empty where
  initial := fun _ => Domain.BenchState.initial
  view := view
  handleEvent := fun s ev elementEvent => match elementEvent with
    | ⟨.click, _⟩ => some (applyEvent s ev, [])
    | _ => none
  edit := fun s f text => some (applyEdit s f text, [])
  message := fun _ msg => nomatch msg
  decodeNamed := fun _ _ => .error (.codec .badTag)
  commandImage := fun _ cmd => nomatch cmd
  appCommit := fun s => s.commit
  descriptor := "benchmark-conformance/1"

end App
