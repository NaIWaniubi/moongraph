# MoonGraph 接口契约（v1 + Web v2）

## 图模型（`@moongraph.core`）

```mbt
pub(all) enum Value {
  Null, Int(Int64), Float(Double), Bool(Bool), Str(String), List(Array[Value])
}
pub(all) struct Node { id : Int64, labels : Array[String], props : HashMap[String, Value] }
pub(all) struct Edge { id : Int64, from : Int64, to : Int64, kind : String, props : HashMap[String, Value] }
pub(all) struct Graph {
  mut nodes : HashMap[Int64, Node]
  mut edges : HashMap[Int64, Edge]
  mut edge_order : Array[Int64]
  mut outgoing : HashMap[Int64, Array[Int64]]
  mut incoming : HashMap[Int64, Array[Int64]]
  /* label/kind/property indexes and id counters */
}
pub fn Graph::new() -> Graph
pub fn Graph::add_node(self : Graph, labels : Array[String], props : HashMap[String, Value]) -> Int64
pub fn Graph::add_edge(self : Graph, from : Int64, to : Int64, kind : String, props : HashMap[String, Value]) -> Int64 raise GraphError
pub fn Graph::nodes_with_label(self : Graph, label : String) -> Array[Int64]
pub fn Graph::nodes_with_property(self : Graph, label : String, prop : String, value : Value) -> Array[Int64]
pub fn Graph::out_edges(self : Graph, id : Int64) -> Array[Int64]
```

`edge_order` 保留插入顺序，保证 snapshot 恢复后的 BFS/DFS 与查询排序确定。

## 存储/WAL（`@moongraph.storage`）

```mbt
pub fn encode_snapshot(graph : Graph) -> Bytes
pub fn decode_snapshot(data : Bytes) -> Graph raise StorageError
pub fn encode_wal_entry(entry : WalEntry) -> Bytes
pub fn recover_wal(data : Bytes) -> WalRecovery
```

`WalEntry` 支持 AddNode/AddEdge；帧格式为 `length:u32le + payload + crc32:u32le`。恢复保留完整前缀，`WalStop` 为 Complete/Truncated/Checksum/Invalid。

## Cypher（`@moongraph.cypher`）

```mbt
pub fn parse_cypher(input : String) -> Array[Clause] raise ParseError
pub fn execute(graph : Graph, clauses : Array[Clause]) -> Array[Row] raise QueryError
pub fn execute_with_options(graph : Graph, clauses : Array[Clause], options : ExecuteOptions) -> Array[Row] raise QueryError
pub fn explain(graph : Graph, clauses : Array[Clause]) -> QueryPlan
```

支持：

```cypher
MATCH (u:User)-[r:RATED*1..3]->(m:Movie)
WHERE u.id = 1 AND r.rating >= 4
RETURN m.title, avg(r.rating) AS score
ORDER BY score DESC LIMIT 10
```

- 节点/关系模式、属性 map、比较/逻辑/算术、RETURN 别名、COUNT/SUM/AVG/MIN/MAX、ORDER BY、LIMIT、可变长路径。
- ORDER BY 按 RETURN 别名排序。
- `ExecuteOptions` 限制路径深度、展开节点、中间结果和关系去重数量；超限返回 `QueryError::DepthLimit` 或 `QueryError::Budget`。无 ORDER BY/聚合时 LIMIT 在匹配阶段提前停止。
- 不支持完整 Cypher、写事务、OPTIONAL、UNION、WITH、存储过程。

## 算法（`@moongraph.algo`）

```mbt
pub fn bfs(graph : Graph, start : Int64) -> Array[Int64]
pub fn dfs(graph : Graph, start : Int64) -> Array[Int64] raise AlgorithmError
pub fn dfs_with_limits(graph : Graph, start : Int64, max_depth : Int, max_expansions : Int) -> Array[Int64] raise AlgorithmError
pub fn shortest_path(graph : Graph, start : Int64, goal : Int64) -> Array[Int64]?
pub fn connected_components(graph : Graph) -> Array[Array[Int64]]
pub fn pagerank(graph : Graph, damping : Double, iterations : Int) -> HashMap[Int64, Double]
```

连通分量按弱连通计算；PageRank 处理悬挂节点并按迭代次数收敛。DFS 使用显式栈，深度或展开数量超限返回 `AlgorithmError`。

## CLI

```text
moongraph import --db DIR --format csv --nodes FILE --edges FILE
moongraph query --db DIR --query 'MATCH ... RETURN ...' [--explain]
moongraph algo --db DIR --name pagerank --iterations 20
moongraph algo --db DIR --name bfs --start 1
moongraph algo --db DIR --name shortest --start 1 --goal 4
moongraph algo --db DIR --name components
moongraph wal --db DIR
moongraph bench --nodes 100000 --edges 1000000
```

CSV 节点：`id,labels,propsJSON`；边：`id,from,to,kind,propsJSON`。labels 用 `|` 分隔。

## 图导入（`@moongraph.importer`）

```mbt
pub(all) struct ImportResult {
  graph : @core.Graph
  errors : Array[String]
}

pub fn import_graph_csv(nodes_text : String, edges_text : String) -> ImportResult
pub fn import_graph_json(text : String) -> ImportResult
```

CSV 格式与 CLI 一致：节点 `id,labels,propsJSON`，关系 `id,from,to,kind,propsJSON`，labels 用 `|` 分隔。JSON 图为 `{ "nodes": [...], "edges": [...] }`，节点/关系均支持 `props` 对象。导入逐行收集错误，保留有效节点与边；重复 ID、缺失端点、非法 JSON 和非法属性都会写入 `errors`。

## WASM

旧协议保持兼容：

```text
["moongraph-web-v1", "graph"]
["moongraph-web-v1", "query", cypher]
["moongraph-web-v1", "algo", name, args]
```

v2 协议：

```text
["moongraph-web-v2", "graph"]
["moongraph-web-v2", "import-csv", NODES_CSV, EDGES_CSV]
["moongraph-web-v2", "import-csv", GRAPH_JSON]
["moongraph-web-v2", "import-json", GRAPH_JSON]
["moongraph-web-v2", "query", GRAPH_JSON, CYPHER]
["moongraph-web-v2", "algo", GRAPH_JSON, NAME, ARGS_JSON]
```

图导入/`graph` 返回：

```json
{
  "protocol": "moongraph-web-v2",
  "command": "import-csv",
  "nodes": [{"id":"1","labels":["User"],"props":{"name":"Alice","age":"30"},"int_props":["age"],"int_list_props":[],"name":"Alice","title":""}],
  "edges": [{"id":"1","from":"1","to":"3","kind":"RATED","props":{"rating":"5"},"int_props":["rating"],"int_list_props":[]}],
  "counts": {"nodes": 1, "edges": 1},
  "errors": []
}
```

Web v2 中所有 ID 和 Int64 属性值均为十进制字符串；`int_props` / `int_list_props` 显式标记需恢复为 Int64 的字段，未标记字符串（包括 `"123"`）保持字符串。混合或嵌套列表使用 `int_list_indices` 按属性记录 Int64 元素路径，例如 `{"mixed":[[0],[2]]}` 表示 `mixed[0]` 与 `mixed[2]` 为 Int64；嵌套路径为 `[[0,1]]`。无效标记或越界路径返回导入错误，不静默改类型。浏览器往返与算法参数不经过 JavaScript Number。

`query` 返回 `columns`、`rows`，以及核心 `QueryPlan`：

```json
{
  "protocol": "moongraph-web-v2",
  "command": "query",
  "columns": ["title"],
  "rows": [["Matrix"]],
  "plan": {"steps":["INDEX_SEEK Movie","EXPAND_OUTGOING","FILTER_WHERE","PROJECT_RETURN","ORDER_BY","LIMIT"],"estimated_rows":1,"index_used":true},
  "elapsed_us": 12,
  "highlight": {"node_ids":["3"],"edge_ids":[]},
  "row_highlights": [{"node_ids":["3"],"edge_ids":[]}]
}
```

`algo` 的 `NAME` 支持 `pagerank`、`bfs`、`dfs`、`shortest`、`components`；`ARGS_JSON` 分别为 `{"iterations":30,"damping":0.85}`、`{"start":1}`、`{"start":1}`、`{"start":1,"goal":4}`、`{}`。返回 `name`、真实 `result`、`elapsed_us` 与 `highlight`。

浏览器只负责 File API、SVG 渲染和交互；CSV 图语义、Cypher 解析/计划/执行与算法均在 MoonBit WASM 核心完成。


## v0.3.0 新增接口

核心（`@core`）：
- `Graph::set_node_prop(Int64, String, Value)` / `Graph::set_edge_prop(Int64, String, Value)`
- `Graph::remove_node(Int64)` / `Graph::remove_edge(Int64)` / `Graph::has_edges(Int64)`

Cypher（`@cypher`）：
- `Clause::Create(Array[Pattern])` / `Clause::Merge(Pattern)` / `Clause::Set(Array[SetItem])` / `Clause::Delete(Array[DeleteItem])`
- `SetItem { variable, prop, value : Expr }`、`DeleteItem { variable, detach : Bool }`
- `EdgePattern` 新增 `props : @hashmap.HashMap[String, @core.Value]`

存储（`@storage`）：
- `WalEntry::SetNodeProp(Int64, String, Value)` / `WalEntry::SetEdgeProp(Int64, String, Value)` / `WalEntry::DeleteNode(Int64)` / `WalEntry::DeleteEdge(Int64)`
- `apply_wal_entry(@core.Graph, WalEntry)` / `encode_graph_wal(@core.Graph) -> Bytes`

CLI/WASM：
- `moongraph exec --db DIR --query CYPHER`
- `["moongraph-web-v2", "mutate", GRAPH_JSON, CYPHER]`
