# MoonGraph 实施计划

## 目标

纯 MoonBit 属性图数据库查询引擎：存储、索引、Cypher 子集、规划器、WAL、图可视化；对标 Neo4j/TinkerPop，算法对 NetworkX。

## 切片

1. **S0 契约**：属性图模型、Cypher 子集、事务/WAL、错误。
2. **S1 存储**：node/edge、属性类型、持久化 snapshot + WAL、恢复。
3. **S2 索引**：label、属性等值、组合索引；查询计划统计。
4. **S3 Cypher**：MATCH/WHERE/RETURN/ORDER BY/LIMIT、聚合、路径。
5. **S4 算法**：BFS、DFS、最短路径、PageRank、连通分量；NetworkX 对拍。
6. **S5 CLI/可视化**：CVE 导入、Cypher 查询、JSON/SVG 输出。
7. **S6 验收**：MovieLens + Neo4j 参考结果、10 万节点/百万边、崩溃恢复。

## 验收断言

| ID | 断言 |
|---|---|
| GR-A1 | check/test/native/WASM 全绿 |
| GR-A2 | Cypher 黄金查询与 Neo4j 一致 |
| GR-A3 | 算法结果与 NetworkX 一致 |
| GR-A4 | 100k 节点/1M 边 benchmark 有原始输出 |
| GR-A5 | WAL kill -9 恢复无丢失 |
| GR-A6 | 计划器对索引/全扫选择可解释 |
| GR-A7 | 可视化 Demo 可运行 |

## 风险与回滚

- Cypher 只支持冻结子集；不声称完整 Neo4j 兼容。
- MovieLens 数据版本和转换脚本必须固定；外部数据不打包进仓库。
- 图算法浮点结果使用容差并记录容差来源。
