fn budget_graph() -> @core.Graph {
  let graph = @core.Graph::new()
  let a = graph.add_node(["Root"], @hashmap.HashMap([]))
  let b = graph.add_node(["N"], @hashmap.HashMap([]))
  let c = graph.add_node(["N"], @hashmap.HashMap([]))
  let _ = graph.add_edge(a, b, "E", @hashmap.HashMap([])) catch { _ => 0L }
  let _ = graph.add_edge(a, c, "E", @hashmap.HashMap([])) catch { _ => 0L }
  graph
}

fn options(
  max_depth : Int,
  max_expansions : Int,
  max_results : Int,
  max_relationships : Int,
) -> @cypher.ExecuteOptions {
  @cypher.ExecuteOptions::{
    max_depth: max_depth,
    max_expansions: max_expansions,
    max_results: max_results,
    max_relationships: max_relationships,
  }
}

fn execute_with_options(
  graph : @core.Graph,
  query : String,
  options : @cypher.ExecuteOptions,
) -> Array[@cypher.Row] {
  let clauses = @cypher.parse_cypher(query) catch { error => fail(error.to_string()) }
  @cypher.execute_with_options(graph, clauses, options) catch { error => fail(error.to_string()) }
}

fn expect_query_error(
  graph : @core.Graph,
  query : String,
  options : @cypher.ExecuteOptions,
  expected : @cypher.QueryError,
) -> Unit raise {
  let clauses = @cypher.parse_cypher(query) catch { error => fail(error.to_string()) }
  let mut caught : @cypher.QueryError? = None
  let _ = @cypher.execute_with_options(graph, clauses, options) catch { error =>
    {
      caught = Some(error)
      []
    }
  }
  match caught {
    Some(error) => assert_eq(error, expected)
    None => fail("expected controlled QueryError: " + expected.to_string())
  }
}

test "path LIMIT stops before a later expansion would exceed budget" {
  let graph = budget_graph()
  let rows = execute_with_options(
    graph,
    "MATCH (n:N) RETURN id(n) AS id LIMIT 1",
    options(8, 1, 8, 8),
  )
  assert_eq(rows.length(), 1)
}

test "early LIMIT does not discard rows before WHERE filtering" {
  let graph = budget_graph()
  let rows = execute_with_options(
    graph,
    "MATCH (n:N) WHERE n = 999 RETURN id(n) AS id LIMIT 1",
    options(8, 100, 8, 8),
  )
  assert_eq(rows.length(), 0)
}

test "variable path depth over budget returns controlled QueryError" {
  expect_query_error(
    budget_graph(),
    "MATCH (a:Root)-[:E*1..2]->(b:N) RETURN id(a) AS id",
    options(1, 100, 100, 100),
    @cypher.QueryError::DepthLimit(1),
  )
}

test "variable path expansion over budget returns controlled QueryError" {
  expect_query_error(
    budget_graph(),
    "MATCH (a:Root)-[:E*1..2]->(b:N) RETURN id(a) AS id",
    options(8, 1, 100, 100),
    @cypher.QueryError::Budget("expanded nodes"),
  )
}

test "variable path intermediate results over budget return controlled QueryError" {
  expect_query_error(
    budget_graph(),
    "MATCH (a:Root)-[:E*1..2]->(b:N) RETURN id(a) AS id",
    options(8, 100, 1, 100),
    @cypher.QueryError::Budget("intermediate results"),
  )
}

test "variable path relationship dedup over budget returns controlled QueryError" {
  expect_query_error(
    budget_graph(),
    "MATCH (a:Root)-[:E*1..2]->(b:N) RETURN id(a) AS id",
    options(8, 100, 100, 1),
    @cypher.QueryError::Budget("relationships"),
  )
}

test "non-matching edges still consume the relationship scan budget" {
  let graph = @core.Graph::new()
  let a = graph.add_node(["Root"], @hashmap.HashMap([]))
  let b = graph.add_node(["N"], @hashmap.HashMap([]))
  let _ = graph.add_edge(a, b, "E", @hashmap.HashMap([])) catch { _ => 0L }
  for _ in 0..<5 {
    let _ = graph.add_edge(a, b, "X", @hashmap.HashMap([])) catch { _ => 0L }
  }
  expect_query_error(
    graph,
    "MATCH (a:Root)-[:E*1..2]->(b:N) RETURN id(a) AS id",
    options(8, 100, 100, 1),
    @cypher.QueryError::Budget("relationships"),
  )
}

test "variable paths do not reuse a relationship within one path" {
  let graph = @core.Graph::new()
  let a = graph.add_node(["Root"], @hashmap.HashMap([]))
  let b = graph.add_node(["N"], @hashmap.HashMap([]))
  let _ = graph.add_edge(a, b, "E", @hashmap.HashMap([])) catch { _ => 0L }
  let _ = graph.add_edge(b, a, "E", @hashmap.HashMap([])) catch { _ => 0L }
  let rows = execute_with_options(
    graph,
    "MATCH (a:Root)-[:E*1..3]->(b:N) RETURN id(a) AS id",
    options(8, 100, 100, 100),
  )
  assert_eq(rows.length(), 1)
}
