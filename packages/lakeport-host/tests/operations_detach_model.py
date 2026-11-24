"""Deterministic algorithm models only: does not execute Lean or admit proofs."""
import random
import json

def reference(f, target):
    if f is None: return None
    a, kids, rest = f
    if a[0] == target: return rest, (a, kids, None)
    hit = reference(kids, target)
    if hit is not None: return (a, hit[0], rest), hit[1]
    hit = reference(rest, target)
    if hit is not None: return (a, kids, hit[0]), hit[1]
    return None

def iterative(f, target):
    frames = []
    while True:
        if f is not None:
            a, kids, rest = f
            if a[0] == target:
                remaining, cut = rest, (a, kids, None)
                while frames:
                    kind, a, kids, rest = frames.pop()
                    remaining = (a, remaining, rest) if kind == 'down' else (a, kids, remaining)
                return remaining, cut
            frames.append(('down', a, kids, rest))
            f = kids
        elif not frames: return None
        else:
            kind, a, kids, rest = frames.pop()
            if kind == 'down':
                frames.append(('side', a, kids, None))
                f = rest

def run():
    rng = random.Random(0xDE7AC4)
    def tree(budget):
        if budget == 0 or rng.randrange(5) == 0: return None
        k = rng.randrange(budget)
        return ((rng.randrange(9), ('props', rng.randrange(1000))), tree(k), tree(budget-1-k))
    cases = 0
    for _ in range(5000):
        f = tree(rng.randrange(65))
        for target in [rng.randrange(9), 99]:
            assert reference(f, target) == iterative(f, target)
            cases += 1
    leaf = lambda i, rest=None: ((i, ('text', str(i))), None, rest)
    child_first = ((0, ('element', True)), leaf(7), leaf(7, leaf(8)))
    expected = (((0, ('element', True)), None, leaf(7, leaf(8))), leaf(7))
    assert iterative(child_first, 7) == expected
    # Controls reject sibling-first search, cut including rest, and lost rest rebuild.
    assert expected != (((0, ('element', True)), leaf(7), leaf(8)), leaf(7))
    f = leaf(1, leaf(2))
    assert iterative(f, 1)[1] != f
    assert expected[0] != ((0, ('element', True)), None, None)
    for depth in [1, 10, 100, 250]:
        for children in [False, True]:
            f = None
            for i in reversed(range(depth)):
                f = ((i, ('props', i)), f if children else None, None if children else f)
            for target in [0, depth//2, depth-1, depth+1]:
                assert reference(f, target) == iterative(f, target)
                cases += 1
    print(json.dumps({'seed': '0xDE7AC4', 'structural_comparisons': cases,
                      'negative_controls': 3, 'Lean_execution': 'UNRUN'}))
if __name__ == '__main__': run()
