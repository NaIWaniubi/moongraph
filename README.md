# MoonGraph

**纯 MoonBit 属性图数据库：索引、Cypher 子集、快照/WAL、图算法、native CLI 与 WASM 可视化。**

MoonGraph 在同一套 MoonBit 核心中完成节点/边存储、label 与属性索引、Cypher 解析/执行/计划、CRC 保护 WAL 恢复和图算法，可构建为 native 与 WASM。

v0.3.0 增加写入能力：Cypher `CREATE` / `MERGE` / `SET` / `DELETE` / `DETACH DELETE`、边属性模式与匹配、扩展 WAL 条目（Set/Delete）与重放、CLI `exec` 持久化，以及 WASM `mutate` 协议。

## 快速开始

模块已发布到 mooncakes.io：`moon add NaIWaniubi/moongraph`（库用法）；CLI 可按下面步骤从源码构建。

```bash
moon update
moon check
moon test -j 1
moon build --target native --release cmd/main

bin=_build/native/release/build/cmd/main/main.exe
$bin import --db /tmp/moongraph-db --format csv --nodes fixtures/nodes.csv --edges fixtures/edges.csv
$bin query --db /tmp/moongraph-db --query "MATCH (u:User)-[r:RATED]->(m:Movie) WHERE r.rating >= 4 RETURN m.title AS title, r.rating AS rating ORDER BY title ASC"
$bin query --db /tmp/moongraph-db --query "MATCH (u:User {name: 'Alice'}) RETURN u" --explain
$bin algo --db /tmp/moongraph-db --name pagerank --iterations 20
$bin algo --db /tmp/moongraph-db --name shortest --start 1 --goal 4
$bin wal --db /tmp/moongraph-db
$bin bench --nodes 100000 --edges 1000000
$bin exec --db /tmp/moongraph-db --query "MATCH (a:User {name: 'Alice'}) CREATE (a)-[r:KNOWS {since: 2026}]->(b:User {name: 'Bob'}) RETURN r.since AS since"
$bin query --db /tmp/moongraph-db --query "MATCH (a:User {name: 'Alice'}) SET a.verified = true RETURN a.verified AS verified"
```

CLI 输出 JSON；协议或文件错误退出码为 2。

## 浏览器工作台

```bash
bash web/build.sh
node web/serve.mjs 8080
```

打开 `http://127.0.0.1:8080`。中文响应式工作台支持：

- SVG 节点选择、检查器、拖拽布局、滚轮/按钮缩放与查询高亮。
- 节点/关系 CSV 文件导入，错误行报告且保留有效数据。
- Cypher 编辑器、电影/用户/路径预置查询、MoonBit QueryPlan 与耗时。
- 结果表行级“定位”，把节点/边 ID 映射回图中。
- BFS、DFS、最短路径、弱连通分量与 PageRank。
- 键盘焦点、`prefers-reduced-motion`、移动端单列布局，无外部 CDN。

所有 CSV 图语义、Cypher 解析/计划/执行和算法均在 MoonBit WASM 核心中完成；浏览器只负责文件读取、渲染和交互。

```bash
node test/web_node_check.mjs
# 或分包运行
node test/web_v2_node_check.mjs
node test/web_ui_core_check.mjs
```

## Web 协议 v2

```text
["moongraph-web-v2", "graph"]
["moongraph-web-v2", "import-csv", NODES_CSV, EDGES_CSV]
["moongraph-web-v2", "import-csv", GRAPH_JSON]
["moongraph-web-v2", "import-json", GRAPH_JSON]
["moongraph-web-v2", "query", GRAPH_JSON, CYPHER]
["moongraph-web-v2", "algo", GRAPH_JSON, NAME, ARGS_JSON]
```

`query` 返回 `columns`、`rows`、`plan.steps`、`plan.estimated_rows`、`plan.index_used`、`elapsed_us`、汇总 `highlight` 与逐行 `row_highlights`。`algo` 支持 `pagerank`、`bfs`、`dfs`、`shortest`、`components`，返回真实 `result` 与高亮节点。旧 `moongraph-web-v1` 的 `graph/query/algo` 命令保持兼容。

`["moongraph-web-v2", "mutate", GRAPH_JSON, CYPHER]` 在传入图上执行读写 Cypher，返回 `columns`、`rows`、`plan`、`counts` 以及更新后的 `nodes`/`edges`，浏览器工作台可一次往返刷新。

## 已实现

- Node/Edge/Value 模型、有向邻接表、label/kind/属性等值索引。
- 二进制 snapshot、CRC32 WAL 帧、完整前缀恢复、截断/校验/非法尾部报告。
- Cypher：MATCH 节点/关系模式、属性 map、WHERE 比较/逻辑、RETURN 别名、COUNT/SUM/AVG/MIN/MAX、ORDER BY、LIMIT、可变长路径 `*1..3`。
- 可解释计划：label/property index seek 与全扫选择、估计行数。
- BFS、DFS、最短路径、弱连通分量、PageRank。
- CSV/JSON 图导入、native CLI、WASM SVG 交互工作台、NetworkX 对拍。
- v0.3.0 写入 Cypher：`CREATE`（节点与关系，关系可带属性，已绑定变量复用节点）、`MERGE`（单节点模式，存在则复用否则创建）、`SET`（节点/边属性）、`DELETE` 与 `DETACH DELETE`（节点仍有关系时普通 DELETE 报错）。
- v0.3.0 匹配增强：边模式支持属性 `-[r:KIND {prop: value}]->`，MATCH 与 CREATE 共用同一解析；匿名节点自动生成唯一变量名。
- v0.3.0 存储：`WalEntry` 新增 `SetNodeProp` / `SetEdgeProp` / `DeleteNode` / `DeleteEdge`，`recover_wal` 顺序重放；`apply_wal_entry`、`encode_graph_wal` 公开；核心新增 `set_node_prop` / `set_edge_prop` / `remove_node` / `remove_edge` / `has_edges`。
- v0.3.0 CLI/WASM：`moongraph exec --db DIR --query CYPHER` 执行写入并重写 snapshot 与压缩 WAL；`moongraph-web-v2 mutate` 协议返回更新后的图。

## 验证

| 检查 | 结果 |
|---|---|
| MoonBit 测试 | **55/55**（41 base + 14 v0.3.0 upgrade tests） |
| NetworkX | BFS/DFS/最短路/连通分量/PageRank 通过 |
| Cypher 黄金查询 | 过滤、排序、聚合、索引计划通过 |
| WAL | 完整恢复、截断前缀、checksum 停止通过 |
| 随机 Cypher 变异 | 100 组，无 panic |
| native + WASM + Node + browser | 通过 |
| 100k 节点/1M 边 | 构建中位 1.59s；PageRank 中位 8.72s |
| v0.3.0 写入 Cypher | `src/cypher/write_test.mbt` 9 条通过（CREATE/MERGE/SET/DELETE/DETACH DELETE/计划/解析错误） |
| v0.3.0 WAL 重放 | `src/storage/storage_upgrade_test.mbt` 5 条通过（Set/Delete 重放、校验和、图 WAL 往返） |
| v0.3.0 WASM mutate | `node test/web_v2_node_check.mjs` **17/17 passed** |

```bash
python3 -I scripts/crosscheck.py
node test/web_node_check.mjs
```

主线程已完成 MoonBit check/test/native/WASM 与 Node smoke：v2 契约 16/16、UI 核心 5/5、Int64 5/5、路径预算 4/4、空状态 2/2，合计 33/33；真实浏览器查询、计划与图中定位也通过。红绿历史见 `submission/EVIDENCE.md`。

## 边界

- Cypher 是冻结子集：支持 MATCH / WHERE / RETURN / ORDER BY / LIMIT 以及写入子句 CREATE / MERGE / SET / DELETE / DETACH DELETE；不支持完整 Neo4j、存储过程、OPTIONAL、UNION、WITH、列表推导或复杂路径表达式。
- 写入是单查询顺序执行，无多语句事务、回滚或并发写；MERGE 只支持单节点模式；匿名节点与关系不对外暴露稳定变量名。
- ORDER BY 按 RETURN 别名排序；不支持任意表达式排序。
- snapshot/WAL 是单文件、单进程格式，不做并发事务日志或崩溃一致性 fsync 保证；`exec` 写入后重写 snapshot 与压缩 WAL（AddNode/AddEdge 条目），`recover_wal` 同时支持 Set/Delete 条目重放。
- 当前环境未安装 Neo4j，因此查询正确性使用黄金结果与 Python 期望值，算法独立对拍 NetworkX；不宣称 Neo4j 全量兼容。

## v0.3.0 迭代升级
- 可写 Cypher：CREATE / MERGE / SET / DELETE / DETACH DELETE，支持边属性模式与 MATCH 属性过滤。
- WAL：新增 Set/Delete 条目并顺序重放，`encode_graph_wal` 与 `apply_wal_entry` 公开。
- CLI `exec` 与 WASM `mutate` 协议：写入后持久化/返回更新后的图，浏览器工作台可一次往返刷新。
- 核心图操作：set/remove 节点与边、维护 label/kind/property 索引与邻接表。

## 许可证

Apache-2.0。依赖 `moonbitlang/x` 0.5.6（Apache-2.0）提供文件、环境与进程辅助。
