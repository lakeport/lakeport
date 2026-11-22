# Desired metrics for agent-built applications

Date: 2026-11-15. Status: preliminary investigation and proposed experiment design; no comparative runs or results. Russell requested measurement of residual bugs when an agent finishes its goal, token use, closeness to specification and visual appeal, comparing Lakeport with frameworks such as React Native and nsh.dev. These are desired evaluation dimensions; the protocol and pilot sizes below are proposals, not approved numerical release gates.

This extends [00 agent evaluation](00-requirements-and-gates.md#agent-built-app-evaluation-s) and complements [04 specification adequacy](04-specification-adequacy.md#proposed-20-task-benchmark-not-executed). The earlier B01–B20 study isolates contracts/proofs and adequacy; this study evaluates delivery of complete applications. It does not replace that study or change its primary endpoint. It also does not alter architecture, assurance policy or platform gates.

## Preliminary findings

- Existing Lakeport research already proposes fixed briefs, repeated runs, independent oracles, token accounting and fault injection. The missing piece is an app-level delivery scorecard with an explicit stopping point, comparable frameworks and visual judging.
- React Native's [official testing guide](https://reactnative.dev/docs/testing-overview) distinguishes static, component and end-to-end checks. It explains that Node-based component tests omit native platform code; device-level tests observe the delivered experience. Therefore compile success, agent-written tests and proof completion are diagnostics, not substitutes for external acceptance checks.
- The [NSH project site](https://nsh.dev/) describes TSX applications backed by Rust, an agent-oriented CLI and styling options. This makes its documented TSX route a relevant candidate. These are upstream descriptions, not independently verified capabilities or evidence of fewer bugs. Recheck exact releases and target support at experiment entry; retain the historical [pinned source audit](06-exact-nsh-source-audit.md) unchanged.
- [SWE-bench](https://www.swebench.com/SWE-bench/) offers a precedent for reproducible external evaluation of agent patches, with a documented [evaluation harness](https://www.swebench.com/SWE-bench/guides/evaluation/). Its existing-issue repair task differs from greenfield app creation; its scores cannot answer this question.

Sources above were consulted on 2026-11-15. No source establishes a comparative Lakeport advantage. The protocol below is our proposed measurement design, not a method already validated for Lakeport.

## Questions and comparison unit

Test the hypothesis that, for the same product brief, model and resource budget, Lakeport yields fewer observed residual defects **while delivering comparable required behavior**. Separately ask whether it costs fewer tokens or less money, follows the spec more closely, and produces a more appealing app. Report tradeoffs rather than a single overall winner.

One observation is a task × framework configuration × model configuration × repetition × target, with a frozen delivered artifact. A framework configuration includes its language, scaffolder, libraries, backend and build route: for example React Native with a pinned Expo setup is distinct from bare React Native. NSH TSX and NSH Rust are distinct arms. Include Lakeport's proof/contract work in its cost; do not require competitors to mimic Lean architecture or give them zero quality credit for lacking proofs.

Use one genuinely shared target first, selected after capability preflight. Match OS, device, release mode, viewport, services and input data. Do not compare Lakeport web against React Native iOS as if framework alone changed. Publish target gaps separately; unsupported targets cannot be silently dropped from a promised cross-platform delivery. Preserve Lakeport's compiled Lean Wasm and actual-execution gates; no silent JavaScript or remote fallback.

## Define the goal before running it

Freeze and hash a benchmark package before any scored run:

1. A framework-neutral product brief: users, workflows, screens, domain rules, data/persistence, error behavior, target(s), accessibility expectations, visual direction and explicit non-goals. Assign requirement IDs and distinguish mandatory requirements from optional polish.
2. A requirement-to-evidence matrix with visible examples, independent hidden scenarios and scoring rules. Hide cases, not necessary product requirements. Resolve ambiguity before freezing; a spec defect requires a versioned adjudication applied to every arm, preserving earlier outcomes.
3. Deterministic local service fixtures, data, fault schedules and clock controls, including network failure, malformed input, delayed/out-of-order replies and restart/recovery. Use the same public behavior oracle for all frameworks; platform adapters may differ and need calibration.
4. A common goal prompt: deliver the specified application within the declared budget, produce a runnable artifact and reproduction instructions, verify it, then report completion and known limitations. Provide the same product information and tool permissions, plus each framework's legitimate documentation.
5. Model/provider/version, reasoning settings, agent harness, context limits, parallelism, tools, human-help rules, starting repository/dependency versions and time/token/cost caps. Record docs and starter content available to each arm. Select budgets before observing scored outcomes.
6. An independent evaluation package, severity rubric, visual panel procedure, reset/retry policy and evidence manifest. The build agent cannot edit authoritative checks, expected outputs or scoring. Evaluator feedback is withheld until the endpoint is frozen.

Suggested pilot brief: a small appointment-booking app with list/detail navigation, validated booking forms, capacity constraints, persistent bookings, cancellation, loading/empty/error states and a supplied visual direction. Include duplicate submission and stale availability cases. This is a candidate, not a frozen spec. Use an equivalent deterministic service in every arm; do not quietly give one arm a completed backend. A later full-stack lane can include backend authoring with its own cost and correctness checks.

Keep two visual tasks separate if both are desired: implement supplied reference screens (fidelity), and design from a shared mood/brand brief (appeal). Following a reference and being beautiful are different outcomes.

## What “at the end of the agent's goal” means

Stop at the agent's first terminal delivery/final answer, or the first exhausted hard budget, whichever occurs first. Normal build/test/repair work before that endpoint is allowed and charged. Capture source hash, binary/bundle hash, final response, logs and usage, then evaluate that exact artifact without repair. A claim of success is not success evidence. Score early incomplete delivery as incomplete; retain budget exhaustion, refusal and missing artifacts.

If a harness supports continued work after a completion claim, specify that behavior in advance and preserve both the first-claim snapshot and final-budget snapshot. Never choose whichever snapshot makes an arm look better. Subsequent evaluator-guided repairs form a separately budgeted repair phase with their own outcomes; they cannot improve the original endpoint score.

## Core scorecard

| Metric | Definition and collection | Interpretation / limitation |
|---|---|---|
| Delivery success (primary) | Successful runs / all scheduled scored runs: reproducible build and launch, every mandatory acceptance scenario passes, no critical defect or prohibited bypass. Publish numerator and denominator. | Captures usable completion under the budget. A small pilot cannot establish general superiority. |
| Residual defects (primary) | Independently confirmed, deduplicated defects per delivered app, by severity, from a fixed acceptance/fault suite plus equally timed exploratory review. Link each defect to requirement, reproduction and evidence. | Observed defects under this search effort, never total latent bugs. Report missing requirements and blocked journeys alongside counts. |
| Spec adherence (primary) | Sum of frozen requirement weights earned / total frozen weight; each requirement has anchored absent/partial/complete criteria. Report mandatory completion separately. Use unweighted results as a sensitivity check. | Measures closeness to the spec without letting optional polish conceal missing core functions. Requirements, not number of test assertions, determine weight. |
| Agent resource use | Per-run input, cache-read/write, output and reported reasoning tokens under the provider's accounting; API cost at pinned prices; wall-clock duration. Record successful and failed runs. | Compare tokens within a fixed model/tokenizer; raw tokens across models are not equivalent work or cost. Missing usage is unknown, not zero. |
| Visual appeal | Blinded human pairwise preference on matched screens and scripted recordings, with wins/ties/losses and valid judgment count. Anchor ratings for hierarchy, typography, spacing, consistency and polish. | Subjective preference under a defined brief and panel; framework styling can reveal identity. Keep fidelity and usability scores separate. |

Suggested defect severity anchors: critical = data loss, unauthorized action or unusable core journey; major = required workflow wrong or blocked without a reasonable workaround; minor = localized non-blocking behavior or presentation defect. Freeze concrete examples before scoring. Multiple failing tests for one root defect count once; distinct independently actionable defects remain separate. Preserve uncertain duplicates for adjudication. Attribute application/agent, framework, service and harness/environment causes separately without removing framework-caused failures from outcomes.

An app that does not launch has a failed delivery and blocked mandatory journeys, **not zero bugs**. A missing feature counts in adherence and the defect ledger as appropriate, but do not sum these into a misleading combined penalty. Report defect distributions over runnable apps with their selection denominator and report non-runnable counts beside them. Also publish mandatory journey pass rates over all runs, counting app-caused blocked journeys as failures; separately label genuinely unobservable harness failures.

For token accounting, sum every model call across parent, retries, reviewer agents and delegated work before the endpoint. Record cached/uncached input and reasoning as provider fields, avoiding double counting when reasoning is included in output. Tool text becomes charged input when the provider bills it; do not count it again as a separate token total. Separate one-time environment setup, per-app scaffolding, implementation, verification/proof and optional repair. Preserve unavailable phase attribution rather than inventing it.

Report median and spread per run, plus total agent tokens or spend across all attempts / successful deliveries, explicitly undefined if none succeed. This prevents cheap failed attempts or success-only averages from suggesting efficiency. Report evaluator and service/compute costs separately from build-agent cost. Compare quality at fixed budgets and, in later budget sweeps, cost to the same acceptance threshold. Do not allow unlimited work only for the slower arm.

## Visual and usability judging

Use the same seeded content, device, viewport, fonts where specified, appearance mode and capture states. Include error/loading/empty screens and an interaction recording, not just a polished home screen. Randomize order and neutralize framework labels. Use several independent raters, record panel composition, judgments and disagreement, and allow ties. Keep app authors out of the judging panel. Show render failures explicitly and report both all-run delivery and appearance among renderable outputs so exclusions remain visible.

Reference fidelity uses a frozen rubric against supplied designs; pixel differences may diagnose spacing but cannot alone judge native rendering quality. Appeal uses pairwise preference and anchored criteria; usability uses task completion, errors and interaction friction; accessibility uses device checks for labels, focus, text scaling and contrast. Attractive screenshots cannot compensate for inaccessible or broken workflows. Automated image/model judging may be an exploratory secondary measure with recorded model/prompts and calibration against humans; it is not the sole beauty oracle.

## Additional useful diagnostics

| Dimension | Useful observations and purpose |
|---|---|
| Honest completion | Claimed-complete but acceptance-failing runs / claimed-complete runs; separately compare declared limitations with observed failures. Reveals false confidence. |
| Robustness | Fixed fault-scenario pass rate, crashes/hangs, data-loss events, stale-response handling and recovery after restart. Finds bugs outside happy paths. |
| Accessibility | Mandatory accessibility checks passed / applicable checks, with blocked checks explicit. Separates visual polish from practical usability. |
| Repair and evolution | A frozen follow-up change or seeded defect: additional time/tokens, new regressions and retained prior behaviors. Tests maintainability beyond first delivery. |
| Agent friction | Failed build/check cycles, tool failures, human interventions, context retrieval and repair locality. Helps explain costs without equating fewer compiler errors with fewer shipped bugs. |
| Runtime quality | Startup/input latency, memory, bundle/install size and frame misses using the separate [performance plan](00-requirements-and-gates.md#performance-benchmark-plan-s). Avoid mixing different devices or workloads. |
| Assurance and correspondence | Exact checked properties, assumptions/axioms, escapes, contract adequacy and links to actual executed decisions. Additional Lakeport evidence, not proof that every user-visible defect is excluded. |

Keep core reporting small. Use these diagnostics to explain outcomes and guide framework work, not to create an arbitrary composite ranking. Maintain guardrails for missing core features and critical data/security defects when interpreting gains in tokens or appearance.

## Pilot, repetition and inference

Proposed first pilot: one frozen app, three framework configurations, three fresh repetitions each using the same model configuration. Its purpose is harness calibration, feasibility and rough resource estimation, not a statistical superiority claim. Validate the oracle with known-good behavior and deliberately bad variants (missing feature, wrong validation, duplicate write, stale reply and all-error implementation). Keep pilot tasks out of a later held-out headline evaluation if they drive framework or prompt tuning.

For a meaningful follow-up, add several independent app specs covering forms/data, asynchronous effects, navigation and visually rich layouts, with repeated fresh runs. Pair task/model/budget conditions and randomize execution order. Disable cross-run memory; reset services, data and writable state. Choose and disclose cold/warm dependency and prompt-cache policies. Permit normal ecosystem tools in a practical-delivery lane; any constrained-library or equal-documentation lane is a separate experiment. Equal page counts do not imply equal useful context.

Use the same model first to isolate the framework-plus-tooling configuration; later repeat with multiple models to expose model familiarity effects. Do not infer framework-only causation when documentation quality, training familiarity, library ecosystem and maturity also differ. Report those as part of the practical configuration and investigate them with separate ablations if needed.

Publish every task/run outcome, paired differences, spread and uncertainty intervals when sample size supports them. Cluster uncertainty by task for a multi-task study; repetitions and visual judgments are not independent app tasks. Preregister the primary comparisons and any superiority margin before the scored study; use pilot variability to plan sample size. Never select best-of-many runs without reporting all attempts and their cost. A wide interval or mixed outcome is inconclusive, not evidence of equality.

Environment outages receive a frozen, symmetric adjudication/rerun rule with original records retained. Failed builds caused by the app/framework remain scored failures. No numerical improvement target has been adopted; this document defines what to collect first.

## Evidence and next experiment entry gate

Each run manifest should retain: benchmark/spec/oracle revisions and hashes; framework/library/toolchain and model settings; target/device/environment and cache policy; prompt/docs/starter identities; budgets and stop reason; all call IDs and usage; redacted tool trace and changes; source and delivered-artifact hashes; build/install/replay commands and outputs; evaluator scenarios and defect IDs/severity; requirement scores; screenshots/recordings and raw visual judgments; exclusions/adjudications; separate repair-phase results. Preserve secrets outside public receipts.

Before a real benchmark, finish the spec and goal prompt, capability preflight, independent checks, telemetry dry run, seeded-oracle validation, frozen scoring/budgets and reproducible artifact replay for each arm. Lakeport readiness is an entry gate to assess, not assumed here. Use disk-backed task directories under `/home/ubuntu/.cache/lakeport/tasks`, check disk capacity before builds, and retain the existing host/device access rules.

The next authorized scope here is documentation only: no benchmark, app build, installation, goal creation or framework comparison has been run. The future experiment should answer which configurations delivered what quality at what cost, with enough evidence to reproduce the result.
