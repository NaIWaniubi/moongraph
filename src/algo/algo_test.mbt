fn algorithm_graph() -> (Int64, Int64, Int64, Int64, Int64, @core.Graph) {
  let graph = @core.Graph::new()
  let a = graph.add_node(["N"], @hashmap.HashMap([]))
  let b = graph.add_node(["N"], @hashmap.HashMap([]))
  let c = graph.add_node(["N"], @hashmap.HashMap([]))
  let d = graph.add_node(["N"], @hashmap.HashMap([]))
  let e = graph.add_node(["N"], @hashmap.HashMap([]))
  let _ = graph.add_edge(a, b, "E", @hashmap.HashMap([])) catch { _ => 0L }
  let _ = graph.add_edge(a, c, "E", @hashmap.HashMap([])) catch { _ => 0L }
  let _ = graph.add_edge(b, c, "E", @hashmap.HashMap([])) catch { _ => 0L }
  let _ = graph.add_edge(c, d, "E", @hashmap.HashMap([])) catch { _ => 0L }
  (a, b, c, d, e, graph)
}

test "BFS and DFS return reachable nodes" {
  let (a, b, c, d, e, graph) = algorithm_graph()
  assert_eq(@algo.bfs(graph, a), [a, b, c, d])
  assert_eq(@algo.dfs(graph, a) catch { error => abort(error.to_string()) }, [a, b, c, d])
  assert_eq(@algo.bfs(graph, e), [e])
}

test "DFS depth over budget returns controlled AlgorithmError" {
  let (a, _, _, _, _, graph) = algorithm_graph()
  let mut caught : @algo.AlgorithmError? = None
  let _ = @algo.dfs_with_limits(graph, a, 1, 100) catch { error =>
    {
      caught = Some(error)
      []
    }
  }
  match caught {
    Some(error) => assert_eq(error, @algo.AlgorithmError::DepthLimit(1))
    None => abort("expected DFS depth limit error")
  }
}

test "DFS expansion over budget returns controlled AlgorithmError" {
  let (a, _, _, _, _, graph) = algorithm_graph()
  let mut caught : @algo.AlgorithmError? = None
  let _ = @algo.dfs_with_limits(graph, a, 100, 1) catch { error =>
    {
      caught = Some(error)
      []
    }
  }
  match caught {
    Some(error) => assert_eq(error, @algo.AlgorithmError::ExpansionLimit(1))
    None => abort("expected DFS expansion limit error")
  }
}

test "shortest path returns the minimum-hop route" {
  let (a, _, c, d, _, graph) = algorithm_graph()
  assert_eq(@algo.shortest_path(graph, a, d), Some([a, c, d]))
  assert_eq(@algo.shortest_path(graph, d, a), None)
}

test "connected components use weak connectivity" {
  let (_, _, _, _, e, graph) = algorithm_graph()
  let components = @algo.connected_components(graph)
  assert_eq(components.length(), 2)
  assert_true(components.any(fn(component) { component.length() == 4 }))
  assert_true(components.any(fn(component) { component == [e] }))
}

test "PageRank converges to a normalized ranking" {
  let (_, b, c, _, _, graph) = algorithm_graph()
  let ranks = @algo.pagerank(graph, 0.85, 50)
  let mut total = 0.0
  for entry in ranks { total += entry.1 }
  assert_eq(total > 0.999 && total < 1.001, true)
  assert_eq(ranks.get(c).unwrap() > ranks.get(b).unwrap(), true)
}
