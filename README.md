<img src="assets/icon.svg" width="64" height="64" alt="">

# Lakeport

Lakeport is a Lean 4 framework in development for Web, iOS, Android, macOS,
Windows and Linux. Write views in `.lp`, style them with CSS, and use Lean
theorems to check guarantees about the app logic they refer to.

- Web runs compiled Lean WebAssembly and renders through the DOM. Native hosts
  share a C11 wire, CSS and layout engine and mount platform widgets for text
  editing. See the [native CSS milestones](docs/implementation/258-css-native-pathway.md)
  for coverage and verification limits.
- The SDK includes reactive state, typed effects and routes, accessible
  primitives, virtual lists and gesture springs. Device plugins expose
  host-dependent capabilities.
- The CLI handles compilation, development reload, native packaging and MCP.
  Native dependency configuration can delegate graph resolution to Gradle or
  SwiftPM. See [native dependency packaging](docs/implementation/native-dependency-packaging.md).

## Build the CLI from source

With Lean 4.35.0 and a C compiler available, run:

```sh
bash packages/lakeport-cli/build.sh
packages/lakeport-cli/bin/lakeport doctor
```

See the [app lifecycle guide](docs/lifecycle.md) for installation, project
scaffolding, toolchain setup, multi-target builds, signing, upgrades, and CI
canaries, or the [CLI guide](packages/lakeport-cli/README.md) for local
toolchain overrides and build internals. Example projects live in
[examples](examples/), including [Lakeport Chat](examples/lakeport-chat/) and
the [CSS conformance gallery](examples/css-conformance-gallery/).

## Architecture and verification

- [Architecture](docs/architecture.md), [implementation roadmap](docs/implementation-roadmap.md),
  and [decisions and counsel](docs/research/08-decisions-and-counsel.md).
- [Implementation evidence](docs/implementation/README.md) records tested
  configurations, proof scopes and open gates.
- [Frontend-first release strategy](docs/release-strategy.md) describes shared
  versioned contracts and how clients negotiate backend capabilities.

Production readiness, physical-device coverage and distribution have separate
verification gates. The native and Web hosts and external services remain
trusted dependencies of checked Lean app logic.
