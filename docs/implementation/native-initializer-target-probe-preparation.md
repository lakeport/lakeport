# Native initializer target probe preparation

Prepared an unapplied source companion for the initializer semantic tranche.
This is **SOURCE ONLY**: no native compiler, Lean typecheck or CLI was executed
for this target-probe change. Production initializer admission remains blocked.

The active native stub caller now proposes probing the same resolved compiler,
all original flags and clean environment with `-x c ... -E -dM -`, supplying
empty C stdin. It derives concrete ELF class/machine pairs from unique predefined
macro facts, including x86-64 LP64, x32 ILP32, i386, ARM32 and AArch64 LP64.
Android tags must match their exact pair. Linux tags admit supported observed
pairs rather than guessing from host paths. Unknown, contradictory or failed
probes take the compiled reference fallback before cache admission. The cache
identity and object-header validator bind the observed pair.

The GCC preprocessor documents `-dM` with `-E` for macro dumps and its
[preprocessor options](https://gcc.gnu.org/onlinedocs/gcc/Preprocessor-Options.html).
This source uses those facts as a proposed target check; it does not establish
full ABI compatibility or C-to-object provenance.

Task artifacts: `/home/ubuntu/.cache/lakeport/tasks/native-target-probe-source-20261123/`.
The companion applies after the Apple-reference-fallback production v2 patch:

| Artifact | SHA-256 |
| --- | --- |
| `native-target-probe-companion.patch` | `468a6326342405795e929bb4ae02daccd3e9c6e8438b4cb5a64442292f1e5381` |
| Proposed `NativeOpt.lean` | `416fe6119ff41bb7e6688174e98267c7f253fb71239e095fae85e81b4035c47d` |

Patch applicability, full-file forbidden-token checks and 33 prepared Lean guard
fixtures were checked statically. The guards themselves are uncompiled. Native
GCC/Clang, `-m32`/`-mx32`, Android wrapper/include-path, mismatch/failure, clean-env,
cache and object-header runtime tests remain UNRUN. The subsequent
[pure component acceptance](initializer-pure-component-acceptance.md) typechecks
the semantic modules; IO compilation and physical provenance remain separate gates.
