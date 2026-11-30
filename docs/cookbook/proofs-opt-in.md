# Opt-in proofs (`proofs-opt-in`)

App code compiles and ships without proofs; add laws later. Lakeport does not require any `theorem` in your application modules — you can build, check, and ship a full app first and opt into state-machine laws only where they pay off.

## Workflow: ship first, add laws when ready

1. **Write pure state transitions in `src/`** (for example `src/Model.lean` or `src/MobileRoutes.lean`) and your UI in `src/App.lp`.
2. **Check and build with zero proofs**: `lakeport check .` and `lakeport build web .` succeed without any `*Laws.lean` file.
3. **Opt in later**:
   - Starter templates (`default`, `tailwind`, `mobile`) place starter laws outside `src/` under `laws/` (for example `laws/RouteLaws.lean`, `laws/AppLaws.lean`, `laws/ThemeLaws.lean`) so `lakeport check` does not compile them by default.
   - To enable them (or add your own), copy the file into `src/` (e.g. `cp laws/RouteLaws.lean src/RouteLaws.lean`). `lakeport check` automatically compiles and proof-audits every `.lean` and `.lp` file under `srcDir` (`src/`).
   - Optionally add the module name to `roots = ["App", "RouteLaws"]` in `lakefile.toml` if you also run `lake build`.
4. **Zero runtime overhead**: Lean erases every `Prop` / `theorem` during code generation; proofs add 0 bytes to the Wasm or native binary.
5. **Proof audit rules**: Once a theorem is in `src/`, `lakeport check` rejects `sorry` (`sorryAx`) and non-standard axioms. Never leave broken or `sorry`-stubbed theorems in `src/`.

## Minimal example

Checked by: `docs/cookbook/fixtures/src/ProofsOptIn.lean`

```lean
/-! Cookbook fixture for `docs/cookbook/proofs-opt-in.md`. -/
namespace Cookbook.ProofsOptIn

-- Step 1: Plain app state module (compiles and ships with zero proofs)
structure Counter where
  value : Nat := 0
  maxValue : Nat := 10
  deriving DecidableEq, Repr, Inhabited

def increment (c : Counter) : Counter :=
  { c with value := min (c.value + 1) c.maxValue }

def reset (c : Counter) : Counter :=
  { c with value := 0 }

-- Step 2: Optional laws (add later in `src/CounterLaws.lean`; erased to 0 bytes at codegen)
theorem reset_value (c : Counter) : (reset c).value = 0 :=
  rfl

theorem increment_le_max (c : Counter) : (increment c).value ≤ c.maxValue :=
  Nat.min_le_right (c.value + 1) c.maxValue

end Cookbook.ProofsOptIn
```

## Units, limits, and edge cases

- `lakeport check` compiles **every** `.lean` and `.lp` file inside the package's `srcDir` (`src/`), even if it is not imported by `App.lp` or listed in `roots` (`packages/lakeport-cli/src/LakeportCli/Build/LeanCompile.lean`). Keep inactive or experimental law files outside `src/` (such as in `laws/`).
- The `blank` starter template still includes `src/CounterLaws.lean` and `src/Hmr.lean` specifically for testing proof-gated HMR reloads. Application templates (`default`, `tailwind`, `mobile`) keep starter laws under `laws/`.
- Framework-level proofs and `lakeport check` proof-admission gates are unchanged: any theorem placed inside `src/` is still audited for `0 sorryAx` and standard axioms only.

## See also

- `lakeport docs tactic-recipes` (working state-machine proofs and tactic failure fixes)
- `lakeport docs lean-string`
