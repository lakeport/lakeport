# `.lp` & Lean Elaboration Errors

`lakeport check` maps Lean compiler diagnostics back to your original `.lp` line and column and attaches one-line hints (both in terminal output and in the optional `hint` field of `--diagnostics-json`).

## 1. Invalid dotted identifier notation

```text
error: Invalid dotted identifier notation: The expected type of `.inbox` could not be determined
```

Lean only resolves leading-dot constructors like `.inbox` when the surrounding expression fixes an expected inductive type. Inside `.lp` attributes, `if`/`match` branches without a return type annotation, or polymorphic helpers, the expected type is often an unsolved metavariable.

**Fix:** qualify the constructor with its type name, or ascribe the type explicitly:

```lean
inductive Route where
  | inbox
  | settings
  deriving DecidableEq, Repr

-- Prefer: qualify the constructor
def defaultRoute : Route := Route.inbox

-- Or ascribe the expected type
def ascribedRoute := (.inbox : Route)

-- Annotate helper return types so `.inbox` resolves inside branches
def parseRoute (path : String) : Route :=
  if path == "/settings" then .settings else .inbox
```

## 2. Type mismatch in `.lp` elements and children

Common causes inside `.lp` views:

- **Unkeyed mapped lists (`ToChildren (List ...)`):** mapping over a list of elements requires `key={...}` on each item (producing `KeyedView`) because unkeyed `List (StyledView E F)` has no `ToChildren` instance. See `lakeport docs virtual-lists`.
- **Event handler return type:** `StyledApp.handleEvent` returns `Option (D × List C)` (use `some (nextState, cmds)` or `none`), whereas `StyledApp.message` returns `D × List C`.
- **Class names:** `class="..."` in `.lp` resolves to `ClassName`; dynamic expressions in `class={...}` must have type `ClassName` (e.g. `ClassName.combine`). See `lakeport docs lpcss`.

```lean
import LakeportStyle.App

open LakeportStyle

def keyedListView (items : List (Nat × String)) : StyledView Unit Unit :=
  el .ul {} [
    ToChildren.toChildren (items.map fun (id, label) =>
      keyed id (el .li {} [textChild label]))
  ]
```

## 3. `Unknown identifier`

- **Missing import or namespace:** add `import YourModule` at the top of the `.lp`/`.lean` file, `open Namespace`, or qualify the name (`Namespace.ident`).
- **Unknown CSS class (`AppCss.<name>` or `<LocalCss>.<name>`):** define the class in your stylesheet or use a supported utility class. See `lakeport docs lpcss`.

## 4. `failed to synthesize`

Usually a missing `DecidableEq` or `Repr` instance (add `deriving DecidableEq, Repr` on your `inductive`/`structure`) or an unkeyed child list missing `ToChildren` (add `key={...}`).

## 5. Tactic, heartbeat, and termination errors

Application code compiles without proofs. If a proof file hits `Tactic \`split\` failed`, `Tactic \`rewrite\` failed`, `` `simp` made no progress ``, `omega could not prove`, `maximum number of heartbeats`, or `fail to show termination for`:

- Keep optional state-machine proofs in a separate file (see `lakeport docs proofs-opt-in`).
- Use the standard state-machine proof recipes (see `lakeport docs tactic-recipes`).
- Factor large `match` expressions or views into smaller helper `def`s if elaboration hits the heartbeat limit, and add `termination_by` (or `partial` for non-proof helpers) on non-structural recursion.

## 6. Toolchain and object-format errors

- `elan: no default toolchain configured`: run `lakeport setup` or `lakeport doctor --fix` to configure the managed Lean toolchain.
- `'Std.o': Invalid/Unsupported object file format`: host and target objects were mixed; remove stale `.lakeport/` build caches and re-run `lakeport doctor` / `lakeport setup`.

## Verified fixture

The Lean snippets in this page are compiled and checked in [`packages/lakeport-style/tests/CookbookSnippetsTest.lean`](../../packages/lakeport-style/tests/CookbookSnippetsTest.lean).
