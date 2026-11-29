# MoonGraph benchmark

Command:

```bash
moon build --target native --release cmd/main
_build/native/release/build/cmd/main/main.exe bench --nodes 100000 --edges 1000000
```

The benchmark builds a deterministic 100k-node/1M-edge directed graph, then runs 10 PageRank iterations. Three samples are retained in `submission/evidence/bench.json`.

| Metric | Result |
|---|---:|
| Nodes | 100,000 |
| Edges | 1,000,000 |
| Median build | 1,589,956.4 µs |
| Median PageRank | 8,718,791.5 µs |
| Rank sum | ≈ 1.0 |

This measures in-memory graph construction and PageRank, not disk or network I/O.
