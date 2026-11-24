# Lakeport npm Distribution (`packages/lakeport-npm`)

Nothing in this directory is published automatically. Package names (`lakeport`, `create-lakeport`, `@lakeport/cli-*`) require npm org ownership and trusted CI publishing credentials before release.

## Package Layout

- `lakeport/` — Cross-platform JS launcher (`cli.cjs` + `lib/resolve.cjs`).
  - Declares 5 `optionalDependencies` at the identical version:
    - `@lakeport/cli-linux-x64` (`os: ["linux"]`, `cpu: ["x64"]`)
    - `@lakeport/cli-linux-arm64` (`os: ["linux"]`, `cpu: ["arm64"]`)
    - `@lakeport/cli-darwin-arm64` (`os: ["darwin"]`, `cpu: ["arm64"]`)
    - `@lakeport/cli-darwin-x64` (`os: ["darwin"]`, `cpu: ["x64"]`)
    - `@lakeport/cli-win32-x64` (`os: ["win32"]`, `cpu: ["x64"]`)
  - Resolves `lakeport-init` for `lakeport init` (zero toolchain/repo startup dependencies) and `lakeport` for all other subcommands.
  - Verifies the resolved binary's SHA-256 against `@lakeport/cli-<platform>/checksums.json` before execution (rejects missing, invalid, or placeholder checksums).
  - Never uses npm `postinstall` scripts to silently download executables.
  - Emits actionable fallback diagnostics (`npm install --include=optional lakeport`, `scripts/install.sh` / `scripts/install.ps1`, or `LAKEPORT_CLI_BIN`).
- `cli-linux-x64/`, `cli-linux-arm64/`, `cli-darwin-arm64/`, `cli-darwin-x64/`, `cli-win32-x64/` — Platform-specific native binary subpackages.
  - On this Linux x64 workstation, only `cli-linux-x64` contains a locally built native ELF binary (`bin/lakeport`, `bin/lakeport-init`, bundled `lib/libz.so.1`, `lib/libgcc_s.so.1` with `$ORIGIN/../lib` RPATH).
  - Non-linux-x64 subpackages carry `"status": "unbuilt"` in `checksums.json` until populated by `.github/workflows/release-cli.yml` via `scripts/release/package-cli.sh`.
- `create-lakeport/` — Thin `npm create lakeport` shim forwarding all flags (`--template`, `--targets`, `--tailwind`, `--yes`, etc.) to `lakeport init`. For the standalone zero-dependency interactive + non-interactive scaffolder that works even before native CLI installation, see `packages/create-lakeport/`.

## Toolchain Bootstrap & Verification

- Use `lakeport doctor [--json] [--fix] [--target web|android|ios|desktop|all]` to inspect pinned Lean 4.35.0, EMSDK 3.1.44, Tailwind CSS v4.3.5 CLI, prebuilt runtime caches, and OS-native SDKs.
- Use `lakeport setup [--web] [--android] [--ios] [--desktop] [--all] [--check] [--dry-run]` to bootstrap missing pinned toolchains into `$LAKEPORT_HOME/toolchains` (default `~/.cache/lakeport/toolchains/`) with disk-backed staging and SHA-256 verification.
- See `docs/implementation/259-zero-friction-install-and-distribution.md` for full architecture, verification receipts, and remaining cross-platform release gates.

## Offline delivery regression checks

`python3 packages/lakeport-npm/test-pack-locks.py` checks real lock ordering and
scratch refusal with compiler shims and no SDK downloads. CI runs these fixtures.

With the repository proof-audit resource helpers available, the Linux x64
[test-delivery.py](test-delivery.py) runner accepts explicit `--cli`, `--init` and
`--evidence-file` paths. It stages task-owned packages, uses offline npm with
scripts disabled, checks both scaffold routes and checksum refusals, and removes
its staging afterward. It reuses the supplied binaries; it does not compile them
or establish managed-runtime setup readiness. Existing evidence files are never
overwritten.
