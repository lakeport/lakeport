<picture>
  <source media="(prefers-color-scheme: dark)" srcset="brand/github/lakeport/header-dark.svg">
  <img src="brand/github/lakeport/header.svg" alt="Lakeport: Apps your agents can prove." height="96">
</picture>

# Lakeport

[![CI](https://github.com/lakeport/lakeport/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/lakeport/lakeport/actions/workflows/ci.yml?query=branch%3Amain)
[![License: Apache 2.0](https://img.shields.io/badge/license-Apache%202.0-blue)](LICENSE)

Lakeport is a Lean 4 framework for building web, mobile, and desktop apps.
Write views in `.lp`, style them with CSS, and express app rules as theorems
that Lean checks at build time.

[Documentation](https://lakeport.dev/docs) · [Examples](examples/) · [Contributing](CONTRIBUTING.md) · [Version tags](https://github.com/lakeport/lakeport/tags)

## Get started

Lakeport is in development. Source tags currently identify release candidates.
Build the CLI from source with Lean 4.35.0 and a C compiler:

```sh
bash packages/lakeport-cli/build.sh
packages/lakeport-cli/bin/lakeport doctor
```

See the [app lifecycle guide](docs/lifecycle.md) for scaffolding, toolchain setup
and target builds. Try [Lakeport Chat](examples/lakeport-chat/) or the
[CSS conformance gallery](examples/css-conformance-gallery/).

## How it works

- Web apps run compiled Lean WebAssembly and render through the DOM. Native
  hosts share a CSS and layout engine and use platform widgets for text editing.
- The SDK includes reactive state, typed effects and routes, accessibility
  primitives, virtual lists, and motion. Device plugin availability varies by host.
- The CLI provides development reload, packaging, and MCP integration. Native
  dependencies can be resolved through Gradle or SwiftPM.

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


## License

Lakeport is licensed under [Apache 2.0](LICENSE). Third-party code and assets
retain their accompanying licenses and notices.
