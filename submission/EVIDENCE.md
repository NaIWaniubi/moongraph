# MoonGraph evidence

Date: 2026-11-29. Toolchain: MoonBit 0.1.20261023 (3778465), Windows 10.0.22631 x64, Node 24.22.1, NetworkX 3.4.2.

| Gate | Command | Result |
|---|---|---|
| Check | `moon check --deny-warn` | passed |
| Tests | `moon test -j 1` | 20/20 passed |
| Native | `moon build --target native --release cmd/main` | passed |
| WASM | `bash web/build.sh` | passed, 134,206 bytes |
| WASM smoke | `node test/web_node_check.mjs` | 4 nodes, 3 edges, Cypher and PageRank passed |
| Browser demo | local HTTP + real browser click | graph rendered; query returned Inception/Matrix |
| NetworkX | BFS/DFS/shortest/components/PageRank | passed, PageRank tolerance 1e-9 |
| Cypher golden | filter/order/aggregate/explain | passed |
| WAL | complete/truncated/checksum recovery | passed |
| Mutation smoke | 100 random Cypher queries | no panic |
| Benchmark | 100k nodes, 1M edges, 3 runs | build 1.59s; PageRank 8.72s median |
| Clean clone | check/test/native/wasm/node/crosscheck | passed using cached `moonbitlang/x@0.5.6` |

Raw logs are under `submission/evidence/`: `check.log`, `test.log`, `native.log`, `wasm.log`, `web-node.log`, `crosscheck.log`, `clean-clone.log`, and `bench.json`.

## Environment limitations recorded honestly

- Neo4j is not installed in this environment. Cypher correctness is checked with golden results and Python expected values; graph algorithms are independently checked with NetworkX. No full Neo4j compatibility claim is made.
- The clean clone used the existing local `moonbitlang/x@0.5.6` cache because the mooncakes registry TLS endpoint was unavailable during the MoonHTTP clean-clone attempt. The clone had no `_build` directory and rebuilt every artifact.
- The WAL is a single-process append-only format with CRC framing; it does not provide concurrent transactions or fsync-backed crash consistency.

## 独立审查整改

- 所有一元函数在执行前校验参数数量；聚合函数除 `COUNT()` 行计数外均要求一个参数。
- 回归：`ID()`、`SUM()` 返回 QueryError 而不是数组越界，总测试 20/20。

## 最终总验收（2026-11-30）

- 审查修复后重新执行串行 `check --deny-warn`、`test -j 1`、native release、WASM 与 CLI help，全部通过。
- 外部对拍与专项回归重新执行通过。
- 使用新的 `git clone --no-hardlinks` 从最终提交重新构建，`moon update`、check、test、native、WASM 与 smoke 全部通过。
- 原始日志：`evidence/final-gates.log`、`evidence/final-external.log`、`evidence/final-clean-clone.log`。
