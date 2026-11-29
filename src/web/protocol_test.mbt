fn[T] fail(message : String) -> T {
  println(message)
  abort(message)
}

fn int64_graph() -> (@core.Graph, Int64, Int64, Int64) {
  let graph = @core.Graph::new()
  let node_id = 9_007_199_254_740_993L
  let goal_id = 9_007_199_254_740_995L
  let edge_id = 9_007_199_254_740_997L
  graph.add_node_with_id(node_id, ["Big"], @hashmap.HashMap([("external", @core.Int(9_007_199_254_740_993L))]))
  graph.add_node_with_id(goal_id, ["Big"], @hashmap.HashMap([("external", @core.Int(9_007_199_254_740_995L))]))
  let _ = graph.add_edge_with_id(edge_id, node_id, goal_id, "E", @hashmap.HashMap([("weight", @core.Int(9_007_199_254_740_999L))])) catch { error => fail(error.to_string()) }
  (graph, node_id, goal_id, edge_id)
}

fn field(json : Json, name : String) -> Json {
  match json {
    Object(fields) => match fields.get(name) { Some(value) => value; None => fail("missing field: " + name) }
    _ => fail("expected JSON object")
  }
}

fn item(json : Json, index : Int) -> Json {
  match json {
    Array(values) => values[index]
    _ => fail("expected JSON array")
  }
}

test "web Int64 values serialize as decimal strings" {
  assert_eq(@web.value_json(@core.Int(9_007_199_254_740_993L)).stringify(), "\"9007199254740993\"")
  assert_eq(@web.value_json(@core.List([@core.Int(-9_007_199_254_740_993L)])).stringify(), "[\"-9007199254740993\"]")
}

test "web graph IDs and Int64 properties serialize as decimal strings" {
  let (graph, node_id, goal_id, edge_id) = int64_graph()
  let text = @web.graph_report_json(graph, [], "test").stringify(indent=2)
  assert_eq(text.contains("\"id\": \"" + node_id.to_string() + "\""), true)
  assert_eq(text.contains("\"from\": \"" + node_id.to_string() + "\""), true)
  assert_eq(text.contains("\"to\": \"" + goal_id.to_string() + "\""), true)
  assert_eq(text.contains("\"external\": \"" + node_id.to_string() + "\""), true)
  assert_eq(text.contains("\"id\": \"" + edge_id.to_string() + "\""), true)
  assert_eq(text.contains("\"weight\": \"9007199254740999\""), true)
}

test "web query keeps large IDs and properties exact through JSON and highlight" {
  let (graph, node_id, _, edge_id) = int64_graph()
  let text = @web.query_report_json(graph, "MATCH (n:Big {external: 9007199254740993})-[r:E]->(m:Big) RETURN id(n) AS node_id, id(r) AS edge_id, n.external AS external")
  let result = @json.parse(text) catch { error => fail(error.to_string()) }
  let row = item(field(result, "rows"), 0)
  assert_eq(row, Json::array([Json::string(node_id.to_string()), Json::string(edge_id.to_string()), Json::string(node_id.to_string())]))
  assert_eq(field(field(result, "highlight"), "node_ids"), Json::array([Json::string(node_id.to_string())]))
  assert_eq(field(field(result, "highlight"), "edge_ids"), Json::array([Json::string(edge_id.to_string())]))
}

test "web graph round-trip reimports large integer properties as Int64" {
  let (graph, node_id, _, _) = int64_graph()
  let wire = @web.graph_report_json(graph, [], "test").stringify()
  let imported = @importer.import_graph_json(wire)
  assert_eq(imported.errors, [])
  let text = @web.query_report_json(imported.graph, "MATCH (n:Big {external: 9007199254740993}) RETURN id(n) AS node_id, n.external AS external")
  let result = @json.parse(text) catch { error => fail(error.to_string()) }
  assert_eq(item(field(result, "rows"), 0), Json::array([Json::string(node_id.to_string()), Json::string(node_id.to_string())]))
}

test "web round-trip distinguishes numeric-looking strings from marked Int64 properties" {
  let graph = @core.Graph::new()
  let id = graph.add_node(["Typed"], @hashmap.HashMap([
    ("code", @core.Str("123")),
    ("external", @core.Int(123L)),
    ("scores", @core.List([@core.Int(9007199254740993L), @core.Int(2L)])),
    ("mixed", @core.List([@core.Int(123L), @core.Str("x"), @core.Int(9007199254740993L)])),
    ("nested", @core.List([@core.List([@core.Int(7L), @core.Str("8")]), @core.Str("tail")])),
  ]))
  let wire = @web.graph_report_json(graph, [], "test").stringify()
  let imported = @importer.import_graph_json(wire)
  assert_eq(imported.errors, [])
  let node = imported.graph.node(id) catch { error => fail(error.to_string()) }
  assert_eq(node.props.get("code"), Some(@core.Str("123")))
  assert_eq(node.props.get("external"), Some(@core.Int(123L)))
  assert_eq(node.props.get("scores"), Some(@core.List([@core.Int(9_007_199_254_740_993L), @core.Int(2L)])))
  assert_eq(node.props.get("mixed"), Some(@core.List([@core.Int(123L), @core.Str("x"), @core.Int(9_007_199_254_740_993L)])))
  assert_eq(node.props.get("nested"), Some(@core.List([@core.List([@core.Int(7L), @core.Str("8")]), @core.Str("tail")])))
}

test "invalid mixed-list integer paths return an import error" {
  let wire = "{\"nodes\":[{\"id\":\"1\",\"labels\":[\"N\"],\"props\":{\"mixed\":[\"123\"]},\"int_list_indices\":{\"mixed\":[[1]]}}],\"edges\":[]}"
  let imported = @importer.import_graph_json(wire)
  assert_eq(imported.errors.length(), 1)
  assert_eq(imported.errors[0].contains("out of range"), true)
}

test "web shortest algorithm accepts large decimal-string IDs and rejects unsafe numbers" {
  let (graph, node_id, goal_id, _) = int64_graph()
  let args = "{\"start\":\"" + node_id.to_string() + "\",\"goal\":\"" + goal_id.to_string() + "\"}"
  let text = @web.algo_report_json(graph, "shortest", args)
  let result = @json.parse(text) catch { error => fail(error.to_string()) }
  assert_eq(field(field(result, "result"), "path"), Json::array([Json::string(node_id.to_string()), Json::string(goal_id.to_string())]))
  let rejected = @web.algo_report_json(graph, "shortest", "{\"start\":9007199254740993,\"goal\":9007199254740995}")
  assert_eq(rejected.contains("Int64 decimal string"), true)
}

test "web round-trip preserves integral Float properties as Float" {
  let graph = @core.Graph::new()
  let id = graph.add_node(["Typed"], @hashmap.HashMap([
    ("integral", @core.Float(1.0)),
    ("fraction", @core.Float(1.5)),
    ("mixed", @core.List([@core.Float(2.0), @core.Int(3L), @core.Str("4")])),
  ]))
  let wire = @web.graph_report_json(graph, [], "test").stringify()
  let imported = @importer.import_graph_json(wire)
  assert_eq(imported.errors, [])
  let node = imported.graph.node(id) catch { error => fail(error.to_string()) }
  assert_eq(node.props.get("integral"), Some(@core.Float(1.0)))
  assert_eq(node.props.get("fraction"), Some(@core.Float(1.5)))
  assert_eq(node.props.get("mixed"), Some(@core.List([@core.Float(2.0), @core.Int(3L), @core.Str("4")])))
}
