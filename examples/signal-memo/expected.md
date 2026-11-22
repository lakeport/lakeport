# Fixed-graph memo independent oracle

The task brief supplied the discriminators before implementation. These concrete
expectations are now frozen for the mutation run. Fixtures are executable Bool
oracles under stock Lean `--run`; the universal result/certificate/cache proofs
are separately kernel checked. No native decision tactic is used.

- A→B→C (constant 7): cost 5, footprint [A,B,C]. A under [C] faults at C with
  footprint [A,B,C], cost 4; under [B] faults at B with [A,B], cost 2.
- Cached B need 2 cannot hit at depth 1.
- Two reads of constant C cost 4 even though its body runs once; budget 3 exhausts.
  The first completed C survives and hits on a following demand.
- A reads B then C, C reads B, B constant: footprint [A,B,C,B], cost 7,
  three actual bodies and one hit. At caller depth 10, stored A need is 3.
- C succeeds before stale-handle fault: C remains cached and subsequently hits;
  exact direct trace is saw(C),failed(stale), cost 3.
- Sources are never cached; a seeded source cycle also leaves no cache entry.
- Real GraphExamples diamond: value 24, footprint [h3,h1,h0,h2,h1,h0], cost 9,
  one hit. Conditional: value12, [h4,h0], cost2. Handle-list: value24,
  [hl,h0,h1,h0], cost5. Initial handwritten remainders for diamond/list were
  corrected from 33/36 to 31/35 at budget40 after independent charge recount:
  diamond is node1 + read1 + h1cost2 + read1 + h2cost4; list is
  node1 + read1 + source0 + read1 + h1cost2. No evaluator changed for this repair.
- Stale-generation and wrong-output handles beside live cached C do not hit;
  both resolve unknownHandle in this authority because issued full key differs.
- Removing all entries preserves result and logical remainder; repeated A demand
  changes actual bodies from 0 with its valid cache to 3 with empty cache.

Coverage extension before rerunning the surviving child-fault mutant:
A reads B; B reads constant N then stale. Starting empty at budget20/depth3:
exact value result faults unknownHandle(stale), footprint [A,B,N,stale],
remaining14, three executed bodies, cache [N]; re-demand N hits once with zero
bodies and value7. Previously the late-fault fixture only covered a successful
sibling prefix, so discarding a faulting child's returned cache survived all17
runtime oracles. That result is retained in the earlier attempt's runtime log.
For A reads B and B reads N twice, budget6 exhausts after three body entries;
N remains in the private cache and its following demand hits once.
