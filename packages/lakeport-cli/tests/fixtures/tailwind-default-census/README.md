This template deliberately disables automatic source discovery. The census tool
writes one explicit `candidates.txt` beside each copied template and invokes the
installed official Tailwind CLI in nested and optimized modes.

Candidates come from the installed Tailwind 4.3.5 design system's finite
`getClassList()` suggestions for its unmodified default theme. This is not a
handwritten approximation to Tailwind. Enumeration uses an unstable internal
API; actual CSS generation uses the official CLI. The complete source/dependency
hash inventory, class metadata, variant definitions, generated shard fixtures,
compiler logs and outputs live in disk-backed task storage.

The default shard size is 128, hard capped at 256. Families organize work; they
are not a support declaration. Infinite arbitrary/numeric candidates, finite
modifier expansion and variant combinations are separate coverage scopes.
See `docs/implementation/216-tailwind-default-utility-census.md` for commands,
receipt boundaries and executed results.

`default-base-4.3.5.txt` preserves the executed finite suggestion list, with its
hash and scope in `manifest.json`. It contains no variant/modifier expansion and
makes no native support claim. The runner re-enumerates the actual selected
compiler; each run remains bound to that enumeration and its dependency hashes.
