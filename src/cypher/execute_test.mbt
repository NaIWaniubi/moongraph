fn[T] fail(message : String) -> T {
  println(message)
  abort(message)
}

fn sample_graph() -> @core.Graph {
  let graph = @core.Graph::new()
  let alice = graph.add_node(["User"], @hashmap.HashMap([("name", @core.Str("Alice")), ("age", @core.Int(30L))]))
  let bob = graph.add_node(["User"], @hashmap.HashMap([("name", @core.Str("Bob")), ("age", @core.Int(25L))]))
  let carol = graph.add_node(["User"], @hashmap.HashMap([("name", @core.Str("Carol")), ("age", @core.Int(35L))]))
  let matrix = graph.add_node(["Movie"], @hashmap.HashMap([("title", @core.Str("Matrix")), ("year", @core.Int(1999L))]))
  let inception = graph.add_node(["Movie"], @hashmap.HashMap([("title", @core.Str("Inception")), ("year", @core.Int(2010L))]))
  let arrival = graph.add_node(["Movie"], @hashmap.HashMap([("title", @core.Str("Arrival")), ("year", @core.Int(2016L))]))
  let _ = graph.add_edge(alice, matrix, "RATED", @hashmap.HashMap([("rating", @core.Int(5L))])) catch { error => fail(error.to_string()) }
  let _ = graph.add_edge(alice, inception, "RATED", @hashmap.HashMap([("rating", @core.Int(4L))])) catch { error => fail(error.to_string()) }
  let _ = graph.add_edge(bob, matrix, "RATED", @hashmap.HashMap([("rating", @core.Int(3L))])) catch { error => fail(error.to_string()) }
  let _ = graph.add_edge(carol, arrival, "RATED", @hashmap.HashMap([("rating", @core.Int(5L))])) catch { error => fail(error.to_string()) }
  let _ = graph.add_edge(alice, bob, "KNOWS", @hashmap.HashMap([])) catch { error => fail(error.to_string()) }
  let _ = graph.add_edge(bob, carol, "KNOWS", @hashmap.HashMap([])) catch { error => fail(error.to_string()) }
  graph
}

fn run(graph : @core.Graph, query : String) -> Array[@cypher.Row] {
  let clauses = @cypher.parse_cypher(query) catch { error => fail(error.to_string()) }
  @cypher.execute(graph, clauses) catch { error => fail(error.to_string()) }
}

test "Cypher executes indexed match, filter, projection, and ordering" {
  let rows = run(sample_graph(), "MATCH (u:User)-[r:RATED]->(m:Movie) WHERE r.rating >= 4 RETURN m.title AS title, r.rating AS rating ORDER BY title ASC")
  assert_eq(rows.length(), 3)
  assert_eq(rows[0].values[0], @core.Str("Arrival"))
  assert_eq(rows[1].values[0], @core.Str("Inception"))
  assert_eq(rows[2].values[0], @core.Str("Matrix"))
}

test "Cypher computes grouped aggregates" {
  let rows = run(sample_graph(), "MATCH (u:User)-[r:RATED]->(m:Movie) RETURN u.name, avg(r.rating) AS score ORDER BY score DESC")
  assert_eq(rows.length(), 3)
  assert_eq(rows[0].values[0], @core.Str("Carol"))
  assert_eq(rows[0].values[1], @core.Float(5.0))
  assert_eq(rows[1].values[0], @core.Str("Alice"))
  assert_eq(rows[2].values[0], @core.Str("Bob"))
}

test "Cypher expands variable-length paths" {
  let rows = run(sample_graph(), "MATCH (u:User)-[:KNOWS*1..2]->(v:User) RETURN u.name, v.name")
  assert_eq(rows.length(), 3)
}

test "Cypher explain chooses label and property indexes" {
  let graph = sample_graph()
  let clauses = @cypher.parse_cypher("MATCH (u:User {name: 'Alice'}) RETURN u")
  let plan = @cypher.explain(graph, clauses)
  assert_eq(plan.index_used, true)
  assert_eq(plan.estimated_rows, 1)
  assert_eq(plan.steps[0], "INDEX_SEEK User")
}

test "Cypher aggregate over no matches returns one zero row" {
  let rows = run(sample_graph(), "MATCH (n:Missing) RETURN count(n) AS c")
  assert_eq(rows.length(), 1)
  assert_eq(rows[0].values[0], @core.Int(0L))
}

test "Cypher limit truncates ordered rows" {
  let rows = run(sample_graph(), "MATCH (m:Movie) RETURN m.title AS title ORDER BY title DESC LIMIT 2")
  assert_eq(rows.length(), 2)
  assert_eq(rows[0].values[0], @core.Str("Matrix"))
  assert_eq(rows[1].values[0], @core.Str("Inception"))
}
