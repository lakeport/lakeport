# Compiler coordination IO acceptance

The shared `Toolchain` runner now refuses busy locks immediately and refuses
execution when its coordination tools are missing. It retains the existing
`pure-compile.lock` then `lean-build.lock` identities and order. This is a scoped
runner repair, not acceptance of the pending initializer optimizer or a fresh CLI.

## Change

`lockedArgv` and the batch lock holder both use `flock -n` for each lock.
`withCompileLocksUsing` requires exactly two nonempty disk-backed paths and a
positive holder lifetime. Missing `flock` or `timeout` throws before creating
lock directories; the former unlocked callback fallback is removed. Paths are
checked before directory creation and again before launch. `ensureDirs` checks
the temporary, compiler-cache and lock directories before creating them.

## Executed checks

Pinned Lean 4.35.0 compiled the current `Ffi`, `Types` and `Toolchain` modules
with `-j1 -DwarningAsError=true`. The committed
`packages/lakeport-cli/tests/compiler_lock_io_test.lean` also passed strict
typechecking and actual IO execution against those fresh modules.

The test enters the callback with both locks free, propagates a callback
exception and reacquires afterward, and independently holds each lock to check
refusal followed by successful reacquisition. Missing tools, malformed lock
counts, blank paths, zero lifetime, a failed holder handshake, lexical shared
memory paths and a disk symlink into shared memory all refuse without entering
the callback. Missing tools leave the prospective parent directory absent.
Three separate interpreter processes test symlinked temporary, compiler-cache
and lock directories; each refuses before creating the other directories.
The argument check preserves both canonical identities and their order.

Actual compiler launches and the final test batch held the canonical compile
locks. Callback contention fixtures use private disk lock files and perform no
compiler work. All recorded child RSS caps are 3072 MiB; maximum observed RSS
was 669.8 MiB. Minimum sampled disk free was 10,850,107,392 bytes, above the
10 GiB floor. Resource guards ran before, during and after child execution;
the OOM maximum remained 11.

Evidence is retained under
`/home/ubuntu/.cache/lakeport/tasks/compiler-lock-io-acceptance-20261123`, including
fresh modules, generated FFI wrapper C, shared libraries, command/source
observations, original diagnostics and `final-test-summary.json`.

## Limits and diagnostics

The first interpreter attempt loaded only the C FFI implementation and failed
to find Lean's generated wrapper symbols. Compiling those wrappers and loading
the combined shared library resolved that harness failure; the failed receipt
is retained. The unchanged C FFI build emitted its existing HTTP path
format-truncation warning; no warning-free C build is claimed here.

The holder lifetime remains finite and callers still need their existing
bounded-execution policy. These tests do not prove arbitrary callback process
cleanup or establish a general filesystem race guarantee. The production
initializer C-to-object observer, combined CLI build and platform consumers
remain separate acceptance gates.
