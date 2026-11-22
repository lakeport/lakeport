This directory retains the original independent differential runner source while
schema-1 guarantee migration is incomplete. `LegacyDifferential.lean` is the exact
pre-migration source (its hash is recorded in the migration receipt). It depends
on the retained `LegacyReference`, `Consumers`, and old Session/Wire modules and
is currently unbuildable against the changed shared Raw/Host interfaces.

The active parent-directory `LegacyDifferential` supplies current Entry2 proof
consumers using the independent AppSlice domain handler and current Session2.
It does not execute this historical differential oracle or claim its test coverage.
Do not delete this retained source, LegacyReference, or the old production modules
on the strength of the current compilation receipt. Total semantic/domain
simulation and the unresolved statement ledger remain separate gates.
