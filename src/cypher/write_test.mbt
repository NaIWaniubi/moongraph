fn[T] write_fail(message : String) -> T {
  println(message)
  abort(message)
}

fn write_run(graph : @core.Graph, query : String) -> Array[@cypher.Row] {
  let clauses = @cypher.parse_cypher(query) catch { error => write_fail(error.to_string()) }
  @cypher.execute(graph, clauses) catch { error => write_fail(error.to_string()) }
}

fn write_run_error(graph : @core.Graph, query : String) -> @cypher.QueryError {
  let clauses = @cypher.parse_cypher(query) catch { error => write_fail("parse error: " + error.to_string()) }
  let rows = @cypher.execute(graph, clauses) catch { error => return error }
  let _ = rows
  write_fail("expected query error")
  abort("unreachable")
}

test "CREATE adds a node and returns its properties" {
  let graph = @core.Graph::new()
  let rows = write_run(graph, "CREATE (n:Person {name: 'Alice', age: 30}) RETURN n.name AS name, n.age AS age")
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].values[0], @core.Str("Alice"))
  assert_eq(rows[0].values[1], @core.Int(30L))
  assert_eq(graph.counts(), (1, 0))
  let node = graph.node(1L) catch { error => write_fail(error.to_string()) }
  assert_true(node.labels.contains("Person"))
}

test "CREATE without RETURN succeeds for write queries" {
  let graph = @core.Graph::new()
  let rows = write_run(graph, "CREATE (:Tag {name: 'x'}), (:Tag {name: 'y'})")
  assert_eq(rows.length(), 0)
  assert_eq(graph.counts(), (2, 0))
}

test "MATCH plus CREATE builds a relationship between bound nodes" {
  let graph = @core.Graph::new()
  let _ = write_run(graph, "CREATE (a:Person {name: 'Alice'}), (b:Person {name: 'Bob'})")
  let rows = write_run(graph, "MATCH (a:Person {name: 'Alice'}), (b:Person {name: 'Bob'}) CREATE (a)-[r:KNOWS {since: 2020}]->(b) RETURN r.since AS since")
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].values[0], @core.Int(2020L))
  assert_eq(graph.counts(), (2, 1))
  let edge = graph.edge(1L) catch { error => write_fail(error.to_string()) }
  assert_eq(edge.kind, "KNOWS")
  assert_eq(edge.from, 1L)
  assert_eq(edge.to, 2L)
}

test "CREATE can add a new node while connected to a matched node" {
  let graph = @core.Graph::new()
  let _ = write_run(graph, "CREATE (:User {name: 'Alice'})")
  let rows = write_run(graph, "MATCH (a:User {name: 'Alice'}) CREATE (a)-[:LIKES]->(b:Movie {title: 'Matrix'}) RETURN b.title AS title")
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].values[0], @core.Str("Matrix"))
  assert_eq(graph.counts(), (2, 1))
}

test "SET updates node and edge properties and keeps the property index" {
  let graph = @core.Graph::new()
  let _ = write_run(graph, "CREATE (a:Person {name: 'Alice'}), (b:Person {name: 'Bob'})")
  let _ = write_run(graph, "MATCH (a:Person {name: 'Alice'}), (b:Person {name: 'Bob'}) CREATE (a)-[r:KNOWS {since: 2020}]->(b)")
  let rows = write_run(graph, "MATCH (n:Person {name: 'Alice'}) SET n.age = 31 RETURN n.age AS age")
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].values[0], @core.Int(31L))
  let edge_rows = write_run(graph, "MATCH ()-[r:KNOWS {since: 2020}]->() SET r.since = 2021 RETURN r.since AS since")
  assert_eq(edge_rows.length(), 1)
  assert_eq(edge_rows[0].values[0], @core.Int(2021L))
  let indexed = graph.nodes_with_property("Person", "age", @core.Int(31L))
  assert_true(indexed.contains(1L))
  let matched = write_run(graph, "MATCH (n:Person {age: 31}) RETURN n.name AS name")
  assert_eq(matched.length(), 1)
  assert_eq(matched[0].values[0], @core.Str("Alice"))
}

test "DELETE removes relationships and DETACH DELETE removes nodes with edges" {
  let graph = @core.Graph::new()
  let _ = write_run(graph, "CREATE (a:Person {name: 'Alice'}), (b:Person {name: 'Bob'})")
  let _ = write_run(graph, "MATCH (a:Person {name: 'Alice'}), (b:Person {name: 'Bob'}) CREATE (a)-[r:KNOWS]->(b)")
  let _ = write_run(graph, "MATCH ()-[r:KNOWS]->() DELETE r")
  assert_eq(graph.counts(), (2, 0))
  let _ = write_run(graph, "MATCH (a:Person {name: 'Alice'}), (b:Person {name: 'Bob'}) CREATE (a)-[r:KNOWS]->(b)")
  let error = write_run_error(graph, "MATCH (n:Person {name: 'Alice'}) DELETE n")
  assert_true(error is @cypher.QueryError::Type(_))
  assert_eq(graph.counts(), (2, 1))
  let _ = write_run(graph, "MATCH (n:Person {name: 'Alice'}) DETACH DELETE n")
  assert_eq(graph.counts(), (1, 0))
}

test "MERGE reuses an existing node and creates a missing one" {
  let graph = @core.Graph::new()
  let _ = write_run(graph, "MERGE (n:Person {name: 'Alice'}) RETURN n")
  let _ = write_run(graph, "MERGE (n:Person {name: 'Alice'}) RETURN n")
  assert_eq(graph.counts(), (1, 0))
  let rows = write_run(graph, "MERGE (n:Person {name: 'Bob'}) RETURN n.name AS name")
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].values[0], @core.Str("Bob"))
  assert_eq(graph.counts(), (2, 0))
}

test "write clauses appear in the query plan" {
  let graph = @core.Graph::new()
  let clauses = @cypher.parse_cypher("CREATE (n:Person {name: 'Alice'}) SET n.age = 30 RETURN n") catch { error => write_fail(error.to_string()) }
  let plan = @cypher.explain(graph, clauses)
  assert_true(plan.steps.contains("CREATE"))
  assert_true(plan.steps.contains("SET_PROPERTIES"))
  assert_true(plan.steps.contains("PROJECT_RETURN"))
}

test "malformed write clauses are rejected by the parser" {
  let _ = @cypher.parse_cypher("SET n.name") catch { _ => return () }
  write_fail("SET without assignment accepted")
  let _ = @cypher.parse_cypher("CREATE") catch { _ => return () }
  write_fail("CREATE without pattern accepted")
}
