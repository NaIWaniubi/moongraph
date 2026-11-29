test "Cypher parser handles match, where, return, order, and limit" {
  let clauses = @cypher.parse_cypher("MATCH (u:User)-[r:RATED*1..3]->(m:Movie) WHERE u.id = 1 AND r.rating >= 4 RETURN m.title, avg(r.rating) AS score ORDER BY score DESC LIMIT 10")
  assert_eq(clauses.length(), 5)
  match clauses[0] {
    @cypher.Match(patterns) => {
      assert_eq(patterns.length(), 1)
      assert_eq(patterns[0].nodes.length(), 2)
      assert_eq(patterns[0].nodes[0].labels[0], "User")
      assert_eq(patterns[0].edges[0].kind, Some("RATED"))
      assert_eq(patterns[0].edges[0].min, 1)
      assert_eq(patterns[0].edges[0].max, 3)
    }
    _ => fail("expected MATCH")
  }
  match clauses[2] {
    @cypher.Return(items) => {
      assert_eq(items.length(), 2)
      assert_eq(items[1].as_name, Some("score"))
    }
    _ => fail("expected RETURN")
  }
  match clauses[4] {
    @cypher.Limit(value) => assert_eq(value, 10)
    _ => fail("expected LIMIT")
  }
}

test "Cypher parser supports node property patterns and boolean expressions" {
  let clauses = @cypher.parse_cypher("MATCH (u:User {name: 'Alice'}) WHERE NOT u.active = FALSE OR u.age >= 18 RETURN u")
  match clauses[0] {
    @cypher.Match(patterns) => assert_eq(patterns[0].nodes[0].props.get("name"), Some(@core.Str("Alice")))
    _ => fail("expected MATCH")
  }
  match clauses[1] {
    @cypher.Where(@cypher.Or(@cypher.Not(_), _)) => ()
    _ => fail("expected OR/NOT expression")
  }
}

test "Cypher parser rejects malformed input with token offsets" {
  let _ = @cypher.parse_cypher("MATCH (u:User RETURN u") catch { error =>
    {
      match error { @cypher.Failure(_, offset) => assert_eq(offset >= 0, true) }
      return
    }
  }
  fail("malformed Cypher accepted")
}

test "Cypher functions reject missing arguments without panic" {
  let graph = @core.Graph::new()
  let id_clauses = @cypher.parse_cypher("RETURN ID()")
  let _ = @cypher.execute(graph, id_clauses) catch { _ => return }
  fail("ID() accepted without an argument")
}

test "Cypher aggregates reject missing arguments except count rows" {
  let graph = @core.Graph::new()
  let sum_clauses = @cypher.parse_cypher("RETURN SUM()")
  let _ = @cypher.execute(graph, sum_clauses) catch { _ => return }
  fail("SUM() accepted without an argument")
}
