# MoonGraph

**纯 MoonBit 属性图数据库：索引、Cypher 子集、快照/WAL、图算法、native CLI 与 WASM 可视化。**

MoonGraph 在同一套 MoonBit 核心中完成节点/边存储、label 与属性索引、Cypher 解析/执行/计划、CRC 保护 WAL 恢复和图算法，可构建为 native 与 WASM。

## 快速开始

```bash
moon update
moon check --deny-warn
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
```

CLI 输出 JSON；协议或文件错误退出码为 2。

## 浏览器演示

```bash
bash web/build.sh
cd web
python -m http.server 8080
```

打开 `http://127.0.0.1:8080`，页面展示 User/Movie 示例图，可执行 Cypher 查询与 PageRank。查询与算法均在 MoonBit WASM 核心中运行。

```bash
node test/web_node_check.mjs
```

## 已实现

- Node/Edge/Value 模型、有向邻接表、label/kind/属性等值索引。
- 二进制 snapshot、CRC32 WAL 帧、完整前缀恢复、截断/校验/非法尾部报告。
- Cypher：MATCH 节点/关系模式、属性 map、WHERE 比较/逻辑、RETURN 别名、COUNT/SUM/AVG/MIN/MAX、ORDER BY、LIMIT、可变长路径 `*1..3`。
- 可解释计划：label/property index seek 与全扫选择、估计行数。
- BFS、DFS、最短路径、弱连通分量、PageRank。
- CSV 导入、native CLI、WASM SVG 图可视化、NetworkX 对拍。

## 验证

| 检查 | 结果 |
|---|---|
| MoonBit 测试 | **20/20** |
| NetworkX | BFS/DFS/最短路/连通分量/PageRank 通过 |
| Cypher 黄金查询 | 过滤、排序、聚合、索引计划通过 |
| WAL | 完整恢复、截断前缀、checksum 停止通过 |
| 随机 Cypher 变异 | 100 组，无 panic |
| native + WASM + Node + browser | 通过 |
| 100k 节点/1M 边 | 构建中位 1.59s；PageRank 中位 8.72s |

```bash
python3 -I scripts/crosscheck.py
node test/web_node_check.mjs
```

## 边界

- Cypher 是冻结子集，不支持完整 Neo4j、写事务、存储过程、OPTIONAL、UNION、WITH、列表推导或复杂路径表达式。
- ORDER BY 按 RETURN 别名排序；不支持任意表达式排序。
- snapshot/WAL 是单文件、单进程格式，不做并发事务日志或崩溃一致性 fsync 保证。
- 当前环境未安装 Neo4j，因此查询正确性使用黄金结果与 Python 期望值，算法独立对拍 NetworkX；不宣称 Neo4j 全量兼容。

## 许可证

Apache-2.0。依赖 `moonbitlang/x` 0.5.6（Apache-2.0）提供文件、环境与进程辅助。
