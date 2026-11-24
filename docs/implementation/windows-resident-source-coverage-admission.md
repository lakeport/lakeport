# Windows refusal receipt resident-source coverage

The [configuration-refusal controller](windows-config-refusal-runner-hardening.md)
previously required only three source-pin paths. Other supplied pins were checked,
but omissions were not detected. A receipt omitting `render_d2d.cpp`, a duplicate
mapped alias, or a newly staged shared header could therefore pass its preflight.

The builder's `host_source_pins.py` and the refusal consumer now share
`required_source_paths`: fixed Windows host/bridge/rendering files and shared C,
the source/header groups copied by the staging recipe, and the minimal CRT inputs.
The producer rejects an incomplete staged source set before emitting successful
pins. The consumer requires coverage of the current source set and rejects two
receipt paths mapping to the same source. Fixed lists are checked against the
production Bash staging lists in a fixture test.

The current repository yields 107 required resident source files. This is a
conservative staging inventory, **not compiler-generated dependency evidence**.
It does not replace runtime archive, Lean closure, toolchain/system-header, app C,
stylesheet or binary provenance, nor prove that a receipt's builder was executed.
Receipts remain unsigned local evidence.

## Executed evidence and remaining gate

Nine controlled fixture groups pass, preserving the valid-PNG baseline requirement,
all refusal cases, bounded transport/owned cleanup and prior receipt checks. New
groups cover producer/consumer coverage, fixed staging-list alignment, omission,
alias duplication and source-set additions. A before/after control confirms all
three bad receipts previously passed and now refuse. Synthetic executables in
these tests are Python doubles, not Windows PE or compiled Lean apps.

The control and source count are retained at
`/home/ubuntu/.cache/lakeport/tasks/polish-orchestration-ixh7p28u/windows-resident-source-coverage-control.json`.
No C/Lean/Windows compiler or real native app ran and no compile lock was acquired.
Historical receipts are unchanged. A fresh source-built chat receipt and actual
Windows valid-image/refusal execution are still required.

The existing SSH resource preflight found `windows-dev` MemFree 1,786,968 KiB,
below the required 5,120 MiB. No native launch followed and no unrelated process
was touched. Session 0, physical DPI/IME/screen-reader and other recorded native
boundaries remain unchanged; local renderer and semantic review delegates were
not polled.
