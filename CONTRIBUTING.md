# Contributing to Lakeport

Open an [issue](https://github.com/lakeport/lakeport/issues) for a bug or to
discuss a change. For a bug, include the Lakeport revision, host OS, target,
command, and smallest reproduction you can share.

1. Fork the repository and create a branch from `main`.
2. Build the CLI using the [README](README.md#get-started). See the
   [CLI guide](packages/lakeport-cli/README.md) for toolchain setup and tests.
3. Run the checks relevant to your change. For app behavior, include the target
   you ran and what you observed. For proof changes, explain the property checked
   and how it relates to the code that runs.
4. Open a pull request with the reason for the change, how you verified it, and
   any targets you could not verify.

The [architecture](docs/architecture.md) and
[implementation roadmap](docs/implementation-roadmap.md) describe the framework
and its current verification gates. See [Contributors](CONTRIBUTORS.md) for
project credits.

## Platform checks in CI

[Consumer Canary](.github/workflows/consumer-canary.yml) builds and exercises
the current revision across the native hosts and web. [Browser Smoke](.github/workflows/browser-smoke.yml)
exercises the deployed Lakeport site and Harbor sign-in on Chrome, Edge,
Firefox, and Safari. It runs daily, can be started manually, and runs on PRs
that change the browser probe or its workflow. Each job records its browser
version and screenshots.

The mobile browser jobs use Safari on iPhone and iPad simulators and Chrome
on Android API 34, 35, and 36 emulators. Each combination runs in a separate
job on a standard GitHub runner. The browser probes use signed-out pages and
check startup and navigation. Physical-device checks require separate hardware.
