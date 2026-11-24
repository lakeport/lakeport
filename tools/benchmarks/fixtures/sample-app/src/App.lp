-- Sample protocol fixture view file (NOT a real compiled Lakeport app benchmark)
view BenchSampleApp where
  <main data-bench-root="true">
    <span data-bench-view-marker="true">LP_BENCH_VIEW_MARKER:initial</span>
    <span data-bench-logic-tag="true">{benchLogicTag}</span>
    <button data-bench-inc="true">Increment</button>
    <span data-bench-state="true">{state.count}</span>
    <input data-bench-id="bench-input" value="lakeport-state-probe" />
    <div data-bench-id="bench-scroll"><div class="scroll-inner">scroll content</div></div>
    <div data-bench-style-probe="true">probe</div>
  </main>
