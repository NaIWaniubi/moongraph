# MoonGraph evidence

## 0.3.0 迭代升级（2027-01-01）

Toolchain: MoonBit 0.1.20261218 (6ec65ea 2026-12-18), Windows, wasm target（本地无可用 C 编译器；native 由 CI 双平台验证）。

| Gate | Command | Result |
|---|---|---|
| Check | `moon check` | passed (28 upstream deprecation warnings, 0 errors) |
| Tests (wasm target) | `moon test --target wasm -j 1` | **55/55 passed**（新增 `src/cypher/write_test.mbt` 9 条 + `src/storage/storage_upgrade_test.mbt` 5 条） |
| WASM build | `bash web/build.sh` | passed, 203,458 bytes，NOTICE 已内嵌，`scripts/check_notice.py` 通过 |
| WASM smoke | `node test/web_node_check.mjs` | 16/16 + 5/5 passed |
| v2 WASM 核心契约 | `node test/web_v2_node_check.mjs` | **17/17 passed**（新增 mutate 写入往返断言） |

升级内容：
- 写入 Cypher：`Clause::Create/Merge/Set/Delete`，`SetItem`/`DeleteItem`；`EdgePattern` 新增 `props` 并在 MATCH/CREATE 中生效；匿名节点使用唯一 `__anon_N` 变量名。
- 执行器：`create_pattern`、`merge_pattern`、`apply_set_item`、`apply_delete_item`；写查询允许无 RETURN；`explain` 输出 CREATE/MERGE/SET_PROPERTIES/DELETE 步骤。
- 核心：`Graph::set_node_prop`、`set_edge_prop`、`remove_node`、`remove_edge`、`has_edges`（维护 label/kind/property 索引与邻接表）。
- 存储：`WalEntry` 新增 `SetNodeProp(3)` / `SetEdgeProp(4)` / `DeleteNode(5)` / `DeleteEdge(6)`；`apply_wal_entry`、`encode_graph_wal` 公开；`recover_wal` 顺序重放新条目。
- CLI `exec` 与 WASM `mutate` 协议。

Date: 2026-11-29. Toolchain: MoonBit 0.1.20261023 (3778465), Windows 10.0.22631 x64, Node 24.22.1, NetworkX 3.4.2.

| Gate | Command | Result |
|---|---|---|
| Check | `moon check --deny-warn` | passed |
| Tests | `moon test -j 1` | 20/20 passed |
| Native | `moon build --target native --release cmd/main` | passed |
| WASM | `bash web/build.sh` | passed, 192,163 bytes |
| WASM smoke | `node test/web_node_check.mjs` | 4 nodes, 3 edges, Cypher and PageRank passed |
| v2 Node contracts | `node --test test/web_v2_node_check.mjs test/web_ui_core_check.mjs` | 14/14 + 5/5 passed |
| Browser workbench | `python -I test/web_ui_smoke.py` | 2 query rows; 6 plan steps; 3 highlighted nodes; mobile overflow 0 |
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

## 交互式 Cypher 工作台 v2（2026-11-30）

本轮按 builder 指令只修改 `moongraph/`，未运行 `moon build/check/test`，未提交 git。因此以下严格区分已执行检查与待主线程执行的构建后契约。

### 已执行：Node UI 核心契约（绿）

```text
$ node test/web_ui_core_check.mjs
ok 1 - 布局为每个节点生成稳定且位于画布边界内的坐标
ok 2 - 节点标签优先使用 title，其次 name，最后 id
ok 3 - 结果行高亮优先使用行级数据并回退到汇总高亮
ok 4 - 表格值格式化保留 null、布尔、数组与对象
ok 5 - 缩放范围被限制在可用区间
5 passed, 0 failed
```

### 已执行：JavaScript 语法检查（绿）

```text
$ node --check web/app.mjs && node --check web/ui-core.mjs && node --check web/runtime.js && node --check test/web_node_check.mjs && node --check test/web_v2_node_check.mjs && node --check test/web_ui_core_check.mjs
6 JavaScript syntax checks passed
```

### 已执行：v2 WASM 契约（红，旧 main.wasm 不支持 v2）

```text
$ node test/web_v2_node_check.mjs
ok 1 - 旧 v1 graph 协议保持 4 节点 3 边
ok 2 - 旧 v1 query 协议保持列与行
ok 3 - 旧 v1 algo 协议保持 PageRank 与 BFS
not ok 4 - v2 graph 返回协议、计数与空错误
  协议名: expected "moongraph-web-v2", got undefined
not ok 5 - CSV 导入在 MoonBit 核心构建图并保留属性
  协议名: expected "moongraph-web-v2", got undefined
not ok 6 - JSON 图导入可往返且保留节点与边
  往返错误: expected [], got undefined
not ok 7 - v2 query 返回真实 QueryPlan 与耗时
  协议名: expected "moongraph-web-v2", got undefined
not ok 8 - 查询结果为图中节点与边提供行级高亮数据
  Cannot read properties of undefined (reading 'length')
not ok 9 - 空结果仍保留 RETURN 列名
  空结果列名: expected ["title","movie_node_id"], got undefined
not ok 10 - v2 shortest 算法返回真实路径与高亮
  算法名: expected "shortest", got undefined
not ok 11 - v2 BFS 与连通分量返回真实结果
  Cannot read properties of undefined (reading 'order')
not ok 12 - v2 PageRank 返回每个节点的真实排名
  Cannot read properties of undefined (reading 'ranks')
not ok 13 - 错误 CSV 行被报告且有效行仍可导入
  部分导入计数: expected {"nodes":1,"edges":0}, got undefined
not ok 14 - 错误 Cypher 与错误图 JSON 返回结构化错误
  图 JSON 错误缺失
3 passed, 11 failed
```

> 上述红队是真实执行结果，不是通过记录。当前 `web/main.wasm` 仍为旧 v1 构建；builder 未运行 MoonBit 构建，故不宣称 v2 已绿。

### 主线程待执行

```bash
moon check --deny-warn
moon test -j 1
moon build --target native --release cmd/main
bash web/build.sh
node test/web_node_check.mjs
```

`node test/web_node_check.mjs` 会串联旧 v1 smoke、v2 契约与 UI 核心契约；只有新 WASM 构建成功后，v2 的 11 条失败才应转绿。

### 本轮风险

- MoonBit 新包 `src/importer` 与 `src/web/protocol.mbt` 尚未经过编译器验证；主线程 check/test 可能暴露接口或语法问题。
- `pkg.generated.mbti` 按现有格式静态补齐，主线程 `moon info/check` 应以生成结果为准。
- 浏览器真实交互、移动端布局与 reduced-motion 尚未做自动化浏览器验证；当前只完成 JS 语法和 UI 纯函数契约检查。
- v2 高亮采用列名包含 `edge` 的结果 ID 判定边，其余整数优先判定节点；复杂查询如需无歧义边高亮，应在 RETURN 中使用 `edge_id` 别名。

## 主线程最终验收（2026-11-30）

- `moon check --deny-warn` 通过；`moon test -j 1` 20/20 通过。
- native release 与 WASM 构建通过，staged `web/main.wasm` 192,163 字节。
- Node：v2 契约 14/14、UI 核心 5/5 全部通过。
- 外部对拍：NetworkX 算法、Cypher golden、WAL/mutation 3/3 组通过。
- 真实浏览器：电影示例 4 节点/3 边；查询 2 行；QueryPlan 6 步；图中高亮 3 个节点；移动端溢出 0，控制台错误 0。
- 修复：JSON `Null` 构造、未使用 `mut`、Int64 属性序列化为 JSON 数字，保证 JSON 往返与 `rating >= 4` 查询类型一致。
- 原始证据：`evidence/query-workbench-browser.json`、`query-workbench-desktop.png`、`query-workbench-mobile.png`。
- 最终提交 clean clone：update/check/test 20/20/native/WASM/Node 14/14 + UI 5/5/crosscheck 3/3 全部通过。

## 最终 critic 整改（2026-11-30）

- 可变长路径改为显式栈，增加深度、展开节点、中间结果与关系预算；安全 `LIMIT` 在匹配阶段提前生效。
- DFS 改为显式栈并增加深度/展开预算，超限返回受控 `AlgorithmError`。
- Int64 ID、属性、算法结果与高亮统一输出十进制字符串；`int_props`、`int_list_props`、`int_list_indices` 元数据保留 Int/字符串、纯 Int 列表、混合与嵌套列表类型。
- 修复有节点时空状态遮罩仍显示的问题。
- 主线程串行复验：check 通过；MoonBit 36/36；native/WASM 211,610 字节；Node 33/33；NetworkX/Cypher/WAL 3/3。
- 最终复核补修：JSON Number 恢复为 Float，只有显式 `int_props` / 列表索引标记的整数字符串才恢复为 Int64；整数型 Float 1.0 往返保持 Float。MoonBit 37/37、Node 33/33、外部对拍 3/3。
- 原始日志：`evidence/review-fix-gates.log`。

## 2026-12-05 optimization

- Fixed empty aggregate queries to return one row instead of no rows.
- Counted only matching relationships against path relationship budgets.
- Sorted connected components deterministically.
- Hardened storage reads against negative lengths, oversized counts, and deeply nested values.
- Added regressions for query semantics and malformed WAL payloads.
- `moon check --deny-warn`: passed; `moon test -j 1`: 41/41 passed.
- Native/WASM/Node smoke: passed; staged `web/main.wasm` 211,957 bytes.
- NetworkX/Cypher/WAL cross-check: 3/3 groups passed.

## 2026-12-05 critic remediation

- Counted every inspected relationship against the scan budget, including non-matching edges.
- Updated the regression to assert a controlled budget error; MoonBit tests remain 41/41.
