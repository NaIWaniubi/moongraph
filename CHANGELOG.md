# Changelog

## 0.3.0 — 2027-01-01

- Writable Cypher subset: `CREATE`, `MERGE` (single node pattern), `SET`, `DELETE`, `DETACH DELETE`.
- Edge property maps in patterns (`-[r:KIND {prop: value}]->`) used by both MATCH and CREATE.
- Extended WAL entries (`SetNodeProp`, `SetEdgeProp`, `DeleteNode`, `DeleteEdge`) with ordered replay; public `apply_wal_entry` and `encode_graph_wal`.
- Core graph mutations: set/remove node and edge, maintaining label/kind/property indexes and adjacency lists.
- CLI `exec` command and WASM `mutate` protocol returning the updated graph.
- 55/55 wasm-target tests, 16/16 + 5/5 + 17/17 Node checks pass.

## 0.2.0 — 2027-01-01

- Initial public release under `NaIWaniubi/moongraph`: property graph core, Cypher subset, snapshot/WAL, algorithms, Apache-2.0 NOTICE compliance, current toolchain CI and WASI host shim.
