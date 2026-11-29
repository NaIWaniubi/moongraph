# MoonGraph 申报书底稿

## 项目名称

MoonGraph — 纯 MoonBit 属性图数据库与 Cypher 查询引擎

## 痛点

MoonBit 生态缺少可嵌入、可编 WASM 的属性图引擎。现有图数据库依赖大型服务或平台绑定，难以在 CLI、浏览器和自动化流水线之间复用同一套查询、索引与算法语义。

## 方案

实现属性图模型、label/kind/属性索引、二进制快照与 CRC WAL、Cypher 子集解析/执行/规划、BFS/DFS/最短路/连通分量/PageRank，并提供 native CLI 与 WASM SVG 图可视化。

## 生态增量

- 图存储、查询、算法全部纯 MoonBit，一份代码同时构建 native 与 WASM。
- Cypher 支持索引规划、聚合、别名排序和可变长路径，计划可解释。
- WAL 保留完整前缀并报告截断、校验和与非法尾部，适合崩溃恢复教学。
- 算法使用 NetworkX 独立对拍，PageRank 浮点容差 1e-9。
- CSV 导入与 JSON 输出适合 MovieLens、CVE、知识图谱等数据管线。

## 验证

- 20/20 MoonBit 测试通过。
- NetworkX 对拍 BFS/DFS/最短路/连通分量/PageRank 全部通过。
- Cypher 黄金查询覆盖过滤、排序、聚合与索引计划。
- 100 组随机 Cypher 无 panic；WAL 截断与校验测试通过。
- native、WASM、Node smoke、真实浏览器演示与 clean clone 通过。
- 100k 节点/1M 边基准：构建中位 1.59 秒，PageRank 中位 8.72 秒。

## 演示

`import` 读取 CSV，`query` 执行 Cypher，`algo` 运行图算法，`wal` 检查恢复；WASM 页面绘制示例图并实时显示查询 JSON。

## 边界

v1 不支持完整 Neo4j、写事务、并发 WAL、OPTIONAL/UNION/WITH 或任意表达式排序。当前环境无 Neo4j，使用黄金结果和 NetworkX 作为独立验证，不冒充全量兼容。
