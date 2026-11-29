fn error_json(message : String) -> String {
  let fields : Map[String, Json] = Map([])
  fields["error"] = Json::string(message)
  Json::object(fields).stringify()
}

fn value_json(value : @core.Value) -> Json {
  match value {
    @core.Null => Json::null()
    @core.Int(number) => @json.to_json(number)
    @core.Float(number) => @json.to_json(number)
    @core.Bool(bool) => @json.to_json(bool)
    @core.Str(text) => Json::string(text)
    @core.List(values) => Json::array(values.map(value_json))
  }
}

fn sample_graph() -> @core.Graph {
  let graph = @core.Graph::new()
  let alice = graph.add_node(["User"], @hashmap.HashMap([("name", @core.Str("Alice"))]))
  let bob = graph.add_node(["User"], @hashmap.HashMap([("name", @core.Str("Bob"))]))
  let matrix = graph.add_node(["Movie"], @hashmap.HashMap([("title", @core.Str("Matrix"))]))
  let inception = graph.add_node(["Movie"], @hashmap.HashMap([("title", @core.Str("Inception"))]))
  let _ = graph.add_edge(alice, matrix, "RATED", @hashmap.HashMap([("rating", @core.Int(5L))])) catch { _ => 0L }
  let _ = graph.add_edge(alice, inception, "RATED", @hashmap.HashMap([("rating", @core.Int(4L))])) catch { _ => 0L }
  let _ = graph.add_edge(bob, matrix, "RATED", @hashmap.HashMap([("rating", @core.Int(3L))])) catch { _ => 0L }
  graph
}

fn prop_string(props : @hashmap.HashMap[String, @core.Value], name : String, default : String) -> String {
  match props.get(name) { Some(@core.Str(value)) => value; _ => default }
}

fn graph_json(graph : @core.Graph) -> Json {
  let nodes = graph.nodes.to_array().map(fn(entry) {
    let node = entry.1
    let fields : Map[String, Json] = Map([])
    fields["id"] = @json.to_json(node.id)
    fields["labels"] = Json::array(node.labels.map(Json::string))
    fields["name"] = Json::string(prop_string(node.props, "name", node.id.to_string()))
    fields["title"] = Json::string(prop_string(node.props, "title", ""))
    Json::object(fields)
  })
  let edges = graph.edges.to_array().map(fn(entry) {
    let edge = entry.1
    let fields : Map[String, Json] = Map([])
    fields["id"] = @json.to_json(edge.id)
    fields["from"] = @json.to_json(edge.from)
    fields["to"] = @json.to_json(edge.to)
    fields["kind"] = Json::string(edge.kind)
    Json::object(fields)
  })
  let root : Map[String, Json] = Map([])
  root["nodes"] = Json::array(nodes)
  root["edges"] = Json::array(edges)
  Json::object(root)
}

fn query_json(graph : @core.Graph, query : String) -> String {
  let clauses = @cypher.parse_cypher(query) catch { error => return error_json(error.to_string()) }
  let rows = @cypher.execute(graph, clauses) catch { error => return error_json(error.to_string()) }
  let columns = if rows.length() > 0 { rows[0].columns } else { [] }
  let values = rows.map(fn(row) { Json::array(row.values.map(value_json)) })
  let root : Map[String, Json] = Map([])
  root["columns"] = Json::array(columns.map(Json::string))
  root["rows"] = Json::array(values)
  Json::object(root).stringify(indent=2)
}

fn algo_json(graph : @core.Graph, name : String, args : String) -> String {
  if name == "pagerank" {
    let iterations = @string.parse_int(args) catch { _ => 20 }
    let ranks = @algo.pagerank(graph, 0.85, iterations)
    let values = ranks.to_array().map(fn(entry) {
      let fields : Map[String, Json] = Map([])
      fields["id"] = @json.to_json(entry.0)
      fields["rank"] = @json.to_json(entry.1)
      Json::object(fields)
    })
    let root : Map[String, Json] = Map([])
    root["ranks"] = Json::array(values)
    Json::object(root).stringify(indent=2)
  } else if name == "bfs" {
    let start = @string.parse_int64(args) catch { _ => 1L }
    let root : Map[String, Json] = Map([])
    root["order"] = Json::array(@algo.bfs(graph, start).map(fn(id) { @json.to_json(id) }))
    Json::object(root).stringify(indent=2)
  } else {
    error_json("unknown algorithm")
  }
}

fn main {
  let args = @env.args()
  if args.length() < 2 {
    println(error_json("usage: moongraph-web-v1 graph | query CYPHER | algo NAME ARGS"))
    return
  }
  let graph = sample_graph()
  match args[1] {
    "graph" => println(graph_json(graph).stringify(indent=2))
    "query" => if args.length() >= 3 { println(query_json(graph, args[2])) } else { println(error_json("query required")) }
    "algo" => if args.length() >= 4 { println(algo_json(graph, args[2], args[3])) } else { println(error_json("algorithm arguments required")) }
    _ => println(error_json("unknown command"))
  }
}
