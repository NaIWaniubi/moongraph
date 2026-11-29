test "graph stores nodes, edges, adjacency, and indexes" {
  let graph = @core.Graph::new()
  let alice = graph.add_node(["User"], @hashmap.HashMap([("name", @core.Str("Alice")), ("age", @core.Int(30L))]))
  let bob = graph.add_node(["User"], @hashmap.HashMap([("name", @core.Str("Bob")), ("age", @core.Int(25L))]))
  let edge = graph.add_edge(alice, bob, "KNOWS", @hashmap.HashMap([("since", @core.Int(2020L))]))
  assert_eq(graph.counts(), (2, 1))
  assert_eq(graph.node(alice).labels[0], "User")
  assert_eq(graph.edge(edge).from, alice)
  assert_eq(graph.out_edges(alice), [edge])
  assert_eq(graph.in_edges(bob), [edge])
  assert_eq(graph.nodes_with_label("User"), [alice, bob])
  assert_eq(graph.edges_with_kind("KNOWS"), [edge])
  assert_eq(graph.nodes_with_property("User", "name", @core.Str("Alice")), [alice])
}

test "graph rejects edges with missing endpoints" {
  let graph = @core.Graph::new()
  let node = graph.add_node(["User"], @hashmap.HashMap([]))
  let _ = graph.add_edge(node, 999L, "KNOWS", @hashmap.HashMap([])) catch { _ => return () }
  fail("missing endpoint accepted")
}

test "graph values compare across numeric types" {
  assert_eq(@core.compare_values(@core.Int(1L), @core.Float(1.0)), 0)
  assert_eq(@core.compare_values(@core.Int(1L), @core.Int(2L)), -1)
  assert_eq(@core.compare_values(@core.Str("a"), @core.Str("b")), -1)
  assert_eq(@core.Value::List([@core.Int(1L)]).display(), "[1]")
}
