# MoonGraph 接口契约（v1）

## 图模型（`@moongraph.core`）

```mbt
pub enum Value { Null, Int(Int64), Float(Double), Bool(Bool), Str(String), List(Array[Value]) }
pub struct Node { id : Int64, labels : Array[String], props : HashMap[String, Value] }
pub struct Edge { id : Int64, from : Int64, to : Int64, kind : String, props : HashMap[String, Value] }
pub struct Graph { mut nodes : HashMap[Int64, Node>, mut edges : HashMap[Int64, Edge> }
pub fn Graph::new() -> Graph
pub fn Graph::add_node(self : Graph, labels : Array[String], props : HashMap[String, Value]) -> Int64
pub fn Graph::add_edge(self : Graph, from : Int64, to : Int64, kind : String, props : HashMap[String, Value]) -> Result[Int64, GraphError] raise
```

## 存储/WAL（`@moongraph.storage`）

```mbt
pub fn encode_snapshot(graph : Graph) -> Bytes raise StorageError
pub fn decode_snapshot(data : Bytes) -> Result[Graph, StorageError] raise
pub fn encode_wal_entry(entry : WalEntry) -> Bytes
pub fn recover_wal(data : Bytes) -> WalRecovery
```

WAL 帧带 CRC；恢复保留完整前缀并报告尾部停止原因。

## Cypher（`@moongraph.cypher`）

```mbt
pub enum Clause {
  Match(Array[Pattern])
  Where(Expr)
  Return(Array[ReturnItem])
  OrderBy(Array[(String, Bool)])
  Limit(Int)
}
pub enum Expr {
  Var(String)
  Prop(Expr, String)
  Literal(Value)
  Eq(Expr, Expr), NEq(Expr, Expr), LT(Expr, Expr), GT(Expr, Expr)
  And(Expr, Expr), Or(Expr, Expr), Not(Expr)
}
pub fn parse_cypher(input : String) -> Result[Array[Clause], ParseError> raise
pub fn execute(graph : Graph, clauses : Array[Clause]) -> Result[Array[Row], QueryError> raise
pub fn explain(graph : Graph, clauses : Array[Clause]) -> QueryPlan
```

v1 语法示例：

```cypher
MATCH (u:User)-[r:RATED]->(m:Movie)
WHERE u.id = 1 AND r.rating >= 4
RETURN m.title, avg(r.rating) AS score
ORDER BY score DESC LIMIT 10
```

支持：节点/关系模式、属性、比较/逻辑、RETURN 别名、COUNT/SUM/AVG/MIN/MAX、ORDER BY、LIMIT、可变长路径 `*1..3`。不支持完整 Cypher、写事务、存储过程。

## 算法（`@moongraph.algo`）

```mbt
pub fn bfs(graph : Graph, start : Int64) -> Array[Int64]
pub fn dfs(graph : Graph, start : Int64) -> Array[Int64]
pub fn shortest_path(graph : Graph, start : Int64, goal : Int64) -> Array[Int64]?
pub fn connected_components(graph : Graph) -> Array[Array[Int64]]
pub fn pagerank(graph : Graph, damping : Double, iterations : Int) -> HashMap[Int64, Double]
```

## CLI

```text
moongraph import --db DIR --format csv --nodes FILE --edges FILE
moongraph query --db DIR 'MATCH ... RETURN ...' [--json]
moongraph algo --db DIR pagerank --iterations 20
moongraph bench --nodes 100000 --edges 1000000
```

## WASM

协议：`["moongraph-web-v1", "query", cypher]`、`["moongraph-web-v1", "algo", name, argsJson]`；浏览器展示图布局和查询结果。
