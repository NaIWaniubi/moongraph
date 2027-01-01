fn error_json(message : String) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["protocol"] = Json::string("moongraph-web-v2")
  fields["error"] = Json::string(message)
  Json::object(fields)
}

pub fn value_json(value : @core.Value) -> Json {
  match value {
    @core.Null => Json::null()
    @core.Int(number) => Json::string(number.to_string())
    @core.Float(number) => @json.to_json(number)
    @core.Bool(bool) => @json.to_json(bool)
    @core.Str(text) => Json::string(text)
    @core.List(values) => Json::array(values.map(value_json))
  }
}

fn props_json(props : @hashmap.HashMap[String, @core.Value]) -> Json {
  let fields : Map[String, Json] = Map([])
  for entry in props { fields[entry.0] = value_json(entry.1) }
  Json::object(fields)
}

fn int_prop_names(props : @hashmap.HashMap[String, @core.Value]) -> Array[String] {
  let names : Array[String] = []
  for entry in props {
    match entry.1 {
      @core.Int(_) => names.push(entry.0)
      _ => ()
    }
  }
  names.sort_by(fn(a, b) { a.lexical_compare(b) })
  names
}

fn int_list_prop_names(props : @hashmap.HashMap[String, @core.Value]) -> Array[String] {
  let names : Array[String] = []
  for entry in props {
    match entry.1 {
      @core.List(values) if values.length() > 0 => {
        let mut all_ints = true
        for value in values {
          match value { @core.Int(_) => (); _ => all_ints = false }
        }
        if all_ints { names.push(entry.0) }
      }
      _ => ()
    }
  }
  names.sort_by(fn(a, b) { a.lexical_compare(b) })
  names
}

fn collect_int_paths(value : @core.Value, path : Array[Int], output : Array[Array[Int]]) -> Unit {
  match value {
    @core.List(values) => {
      for index in 0..<values.length() {
        path.push(index)
        match values[index] {
          @core.Int(_) => output.push(path.map(fn(item) { item }))
          @core.List(_) => collect_int_paths(values[index], path, output)
          _ => ()
        }
        let _ = path.pop()
      }
    }
    _ => ()
  }
}

fn int_list_indices(props : @hashmap.HashMap[String, @core.Value]) -> Json {
  let fields : Map[String, Json] = Map([])
  for entry in props {
    match entry.1 {
      @core.List(values) if values.length() > 0 => {
        let mut all_direct_ints = true
        for value in values {
          match value { @core.Int(_) => (); _ => all_direct_ints = false }
        }
        if !all_direct_ints {
          let paths : Array[Array[Int]] = []
          collect_int_paths(entry.1, [], paths)
          if paths.length() > 0 {
            fields[entry.0] = Json::array(paths.map(fn(path) {
              Json::array(path.map(fn(index) { @json.to_json(index) }))
            }))
          }
        }
      }
      _ => ()
    }
  }
  Json::object(fields)
}

fn prop_string(props : @hashmap.HashMap[String, @core.Value], name : String, default : String) -> String {
  match props.get(name) { Some(@core.Str(value)) => value; _ => default }
}

fn node_json(node : @core.Node, rich : Bool) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["id"] = Json::string(node.id.to_string())
  fields["labels"] = Json::array(node.labels.map(Json::string))
  if rich {
    fields["props"] = props_json(node.props)
    fields["int_props"] = Json::array(int_prop_names(node.props).map(Json::string))
    fields["int_list_props"] = Json::array(int_list_prop_names(node.props).map(Json::string))
    fields["int_list_indices"] = int_list_indices(node.props)
  }
  fields["name"] = Json::string(prop_string(node.props, "name", node.id.to_string()))
  fields["title"] = Json::string(prop_string(node.props, "title", ""))
  Json::object(fields)
}

fn edge_json(edge : @core.Edge, rich : Bool) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["id"] = Json::string(edge.id.to_string())
  fields["from"] = Json::string(edge.from.to_string())
  fields["to"] = Json::string(edge.to.to_string())
  fields["kind"] = Json::string(edge.kind)
  if rich {
    fields["props"] = props_json(edge.props)
    fields["int_props"] = Json::array(int_prop_names(edge.props).map(Json::string))
    fields["int_list_props"] = Json::array(int_list_prop_names(edge.props).map(Json::string))
    fields["int_list_indices"] = int_list_indices(edge.props)
  }
  Json::object(fields)
}

fn sorted_nodes(graph : @core.Graph) -> Array[@core.Node] {
  let nodes = graph.nodes.to_array().map(fn(entry) { entry.1 })
  nodes.sort_by(fn(a, b) { if a.id < b.id { -1 } else if a.id > b.id { 1 } else { 0 } })
  nodes
}

fn sorted_edges(graph : @core.Graph) -> Array[@core.Edge] {
  let edges = graph.edges.to_array().map(fn(entry) { entry.1 })
  edges.sort_by(fn(a, b) { if a.id < b.id { -1 } else if a.id > b.id { 1 } else { 0 } })
  edges
}

fn graph_json(graph : @core.Graph, rich : Bool) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["nodes"] = Json::array(sorted_nodes(graph).map(fn(node) { node_json(node, rich) }))
  fields["edges"] = Json::array(sorted_edges(graph).map(fn(edge) { edge_json(edge, rich) }))
  Json::object(fields)
}

pub fn graph_report_json(graph : @core.Graph, errors : Array[String], command : String) -> Json {
  let fields : Map[String, Json] = Map([])
  let (node_count, edge_count) = graph.counts()
  let counts : Map[String, Json] = Map([])
  counts["nodes"] = @json.to_json(node_count)
  counts["edges"] = @json.to_json(edge_count)
  fields["protocol"] = Json::string("moongraph-web-v2")
  fields["command"] = Json::string(command)
  fields["nodes"] = Json::array(sorted_nodes(graph).map(fn(node) { node_json(node, true) }))
  fields["edges"] = Json::array(sorted_edges(graph).map(fn(edge) { edge_json(edge, true) }))
  fields["counts"] = Json::object(counts)
  fields["errors"] = Json::array(errors.map(Json::string))
  Json::object(fields)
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

fn clause_columns(clauses : Array[@cypher.Clause]) -> Array[String] {
  let mut columns : Array[String] = []
  for clause in clauses {
    match clause {
      @cypher.Return(items) => columns = items.map(fn(item) {
        match item.as_name { Some(name) => name; None => @cypher.expr_name(item.expr) }
      })
      _ => ()
    }
  }
  columns
}

fn rows_json(rows : Array[@cypher.Row], columns : Array[String]) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["columns"] = Json::array(columns.map(Json::string))
  fields["rows"] = Json::array(rows.map(fn(row) { Json::array(row.values.map(value_json)) }))
  Json::object(fields)
}

fn query_legacy_json(graph : @core.Graph, query : String) -> String {
  let clauses = @cypher.parse_cypher(query) catch { error => return error_json(error.to_string()).stringify() }
  let rows = @cypher.execute(graph, clauses) catch { error => return error_json(error.to_string()).stringify() }
  let columns = if rows.length() > 0 { rows[0].columns } else { clause_columns(clauses) }
  rows_json(rows, columns).stringify(indent=2)
}

fn push_unique(values : Array[Int64], value : Int64) -> Unit {
  if !values.contains(value) { values.push(value) }
}

fn sort_ids(values : Array[Int64]) -> Array[Int64] {
  values.sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
  values
}

fn collect_string_highlights(
  graph : @core.Graph,
  text : String,
  node_ids : Array[Int64],
) -> Unit {
  for entry in graph.nodes {
    let node = entry.1
    let mut matched = prop_string(node.props, "name", "") == text || prop_string(node.props, "title", "") == text
    if !matched {
      for entry in node.props {
        match entry.1 {
          @core.Str(value) if value == text => matched = true
          _ => ()
        }
      }
    }
    if matched { push_unique(node_ids, node.id) }
  }
}

fn collect_value_highlights(
  graph : @core.Graph,
  column : String,
  value : @core.Value,
  node_ids : Array[Int64],
  edge_ids : Array[Int64],
) -> Unit {
  let lowered = column.to_lower()
  match value {
    @core.Int(id) => {
      if lowered.contains("edge") && graph.edges.contains(id) {
        push_unique(edge_ids, id)
      } else if graph.nodes.contains(id) {
        push_unique(node_ids, id)
      } else if graph.edges.contains(id) {
        push_unique(edge_ids, id)
      }
    }
    @core.Str(text) => collect_string_highlights(graph, text, node_ids)
    @core.List(values) => {
      for item in values { collect_value_highlights(graph, column, item, node_ids, edge_ids) }
    }
    _ => ()
  }
}

fn highlight_json(node_ids : Array[Int64], edge_ids : Array[Int64]) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["node_ids"] = Json::array(sort_ids(node_ids).map(fn(id) { Json::string(id.to_string()) }))
  fields["edge_ids"] = Json::array(sort_ids(edge_ids).map(fn(id) { Json::string(id.to_string()) }))
  Json::object(fields)
}


/// Execute a read/write Cypher query on a graph and return rows plus the
/// mutated graph snapshot so the browser workbench can refresh in one roundtrip.
pub fn mutate_report_json(graph : @core.Graph, query : String) -> String {
  let started = @bench.monotonic_clock_start()
  let clauses = @cypher.parse_cypher(query) catch { error => return error_json(error.to_string()).stringify() }
  let plan = @cypher.explain(graph, clauses)
  let rows = @cypher.execute(graph, clauses) catch { error => return error_json(error.to_string()).stringify() }
  let elapsed_us = @bench.monotonic_clock_end(started)
  let columns = if rows.length() > 0 { rows[0].columns } else { clause_columns(clauses) }
  let (node_count, edge_count) = graph.counts()
  let counts : Map[String, Json] = Map([])
  counts["nodes"] = @json.to_json(node_count)
  counts["edges"] = @json.to_json(edge_count)
  let plan_fields : Map[String, Json] = Map([])
  plan_fields["steps"] = Json::array(plan.steps.map(Json::string))
  plan_fields["estimated_rows"] = @json.to_json(plan.estimated_rows)
  plan_fields["index_used"] = @json.to_json(plan.index_used)
  let fields : Map[String, Json] = Map([])
  fields["protocol"] = Json::string("moongraph-web-v2")
  fields["command"] = Json::string("mutate")
  fields["columns"] = Json::array(columns.map(Json::string))
  fields["rows"] = Json::array(rows.map(fn(row) { Json::array(row.values.map(value_json)) }))
  fields["plan"] = Json::object(plan_fields)
  fields["elapsed_us"] = @json.to_json(elapsed_us)
  fields["nodes"] = Json::array(sorted_nodes(graph).map(fn(node) { node_json(node, true) }))
  fields["edges"] = Json::array(sorted_edges(graph).map(fn(edge) { edge_json(edge, true) }))
  fields["counts"] = Json::object(counts)
  Json::object(fields).stringify(indent=2)
}

pub fn query_report_json(graph : @core.Graph, query : String) -> String {
  let started = @bench.monotonic_clock_start()
  let clauses = @cypher.parse_cypher(query) catch { error => return error_json(error.to_string()).stringify() }
  let plan = @cypher.explain(graph, clauses)
  let rows = @cypher.execute(graph, clauses) catch { error => return error_json(error.to_string()).stringify() }
  let elapsed_us = @bench.monotonic_clock_end(started)
  let columns = if rows.length() > 0 { rows[0].columns } else { clause_columns(clauses) }
  let all_nodes : Array[Int64] = []
  let all_edges : Array[Int64] = []
  let row_highlights : Array[Json] = []
  for row in rows {
    let row_nodes : Array[Int64] = []
    let row_edges : Array[Int64] = []
    for i in 0..<columns.length() {
      if i < row.values.length() {
        collect_value_highlights(graph, columns[i], row.values[i], row_nodes, row_edges)
      }
    }
    for id in row_nodes { push_unique(all_nodes, id) }
    for id in row_edges { push_unique(all_edges, id) }
    row_highlights.push(highlight_json(row_nodes, row_edges))
  }
  let plan_fields : Map[String, Json] = Map([])
  plan_fields["steps"] = Json::array(plan.steps.map(Json::string))
  plan_fields["estimated_rows"] = @json.to_json(plan.estimated_rows)
  plan_fields["index_used"] = @json.to_json(plan.index_used)
  let fields : Map[String, Json] = Map([])
  fields["protocol"] = Json::string("moongraph-web-v2")
  fields["command"] = Json::string("query")
  fields["columns"] = Json::array(columns.map(Json::string))
  fields["rows"] = Json::array(rows.map(fn(row) { Json::array(row.values.map(value_json)) }))
  fields["plan"] = Json::object(plan_fields)
  fields["elapsed_us"] = @json.to_json(elapsed_us)
  fields["highlight"] = highlight_json(all_nodes, all_edges)
  fields["row_highlights"] = Json::array(row_highlights)
  Json::object(fields).stringify(indent=2)
}

fn algo_legacy_json(graph : @core.Graph, name : String, args : String) -> String {
  if name == "pagerank" {
    let iterations = @string.parse_int(args) catch { _ => 20 }
    let ranks = @algo.pagerank(graph, 0.85, iterations)
    let values = ranks.to_array().map(fn(entry) {
      let fields : Map[String, Json] = Map([])
      fields["id"] = Json::string(entry.0.to_string())
      fields["rank"] = @json.to_json(entry.1)
      Json::object(fields)
    })
    let root : Map[String, Json] = Map([])
    root["ranks"] = Json::array(values)
    Json::object(root).stringify(indent=2)
  } else if name == "bfs" {
    let start = @string.parse_int64(args) catch { _ => 1L }
    let root : Map[String, Json] = Map([])
    root["order"] = Json::array(@algo.bfs(graph, start).map(fn(id) { Json::string(id.to_string()) }))
    Json::object(root).stringify(indent=2)
  } else {
    error_json("unknown algorithm").stringify()
  }
}

fn algo_args_object(text : String) -> Map[String, Json] {
  let json = @json.parse(text) catch { _ => Json::empty_object() }
  match json { Object(fields) => fields; _ => Map([]) }
}

fn arg_int(fields : Map[String, Json], name : String, default : Int) -> Int {
  match fields.get(name) {
    Some(Number(value, ..)) => value.to_int()
    Some(String(value)) => @string.parse_int(value) catch { _ => default }
    _ => default
  }
}

fn arg_int64(fields : Map[String, Json], name : String) -> Int64 raise @algo.AlgorithmError {
  match fields.get(name) {
    Some(Number(value, ..)) => {
      if value < -9_007_199_254_740_991.0 || value > 9_007_199_254_740_991.0 {
        raise @algo.AlgorithmError::InvalidArguments(name + " must be an Int64 decimal string")
      }
      value.to_int64()
    }
    Some(String(value)) => @string.parse_int64(value) catch { _ => raise @algo.AlgorithmError::InvalidArguments(name + " must be an Int64 decimal string") }
    _ => raise @algo.AlgorithmError::InvalidArguments(name + " is required")
  }
}

fn arg_double(fields : Map[String, Json], name : String, default : Double) -> Double {
  match fields.get(name) {
    Some(Number(value, ..)) => value
    Some(String(value)) => @string.parse_double(value) catch { _ => default }
    _ => default
  }
}

fn ranks_json(graph : @core.Graph, iterations : Int, damping : Double) -> Json {
  let ranks = @algo.pagerank(graph, damping, iterations)
  let entries = ranks.to_array()
  entries.sort_by(fn(a, b) { if a.0 < b.0 { -1 } else if a.0 > b.0 { 1 } else { 0 } })
  let values = entries.map(fn(entry) {
    let fields : Map[String, Json] = Map([])
    fields["id"] = Json::string(entry.0.to_string())
    fields["rank"] = @json.to_json(entry.1)
    Json::object(fields)
  })
  let fields : Map[String, Json] = Map([])
  fields["ranks"] = Json::array(values)
  Json::object(fields)
}

pub fn algo_report_json(graph : @core.Graph, name : String, args : String) -> String {
  let started = @bench.monotonic_clock_start()
  let fields = algo_args_object(args)
  let mut result : Map[String, Json] = Map([])
  let node_ids : Array[Int64] = []
  let mut valid = true
  match name {
    "pagerank" => {
      let iterations = if fields.length() == 0 { @string.parse_int(args) catch { _ => 20 } } else { arg_int(fields, "iterations", 20) }
      let damping = arg_double(fields, "damping", 0.85)
      result = match ranks_json(graph, iterations, damping) { Object(value) => value; _ => Map([]) }
      for entry in graph.nodes { push_unique(node_ids, entry.0) }
    }
    "bfs" | "dfs" => {
      let start = if fields.length() == 0 {
        @string.parse_int64(args) catch { _ => 1L }
      } else {
        arg_int64(fields, "start") catch { error => return error_json(error.to_string()).stringify() }
      }
      let order = if name == "bfs" {
        @algo.bfs(graph, start)
      } else {
        @algo.dfs(graph, start) catch { error => return error_json(error.to_string()).stringify() }
      }
      result["order"] = Json::array(order.map(fn(id) { Json::string(id.to_string()) }))
      for id in order { push_unique(node_ids, id) }
    }
    "shortest" => {
      if !fields.contains("start") || !fields.contains("goal") {
        return error_json("shortest requires start and goal").stringify()
      }
      let start = arg_int64(fields, "start") catch { error => return error_json(error.to_string()).stringify() }
      let goal = arg_int64(fields, "goal") catch { error => return error_json(error.to_string()).stringify() }
      match @algo.shortest_path(graph, start, goal) {
        Some(path) => {
          result["path"] = Json::array(path.map(fn(id) { Json::string(id.to_string()) }))
          for id in path { push_unique(node_ids, id) }
        }
        None => result["path"] = Json::null()
      }
    }
    "components" => {
      let components = @algo.connected_components(graph)
      result["components"] = Json::array(components.map(fn(component) { Json::array(component.map(fn(id) { Json::string(id.to_string()) })) }))
      for component in components {
        for id in component { push_unique(node_ids, id) }
      }
    }
    _ => valid = false
  }
  if !valid { return error_json("unknown algorithm").stringify() }
  let elapsed_us = @bench.monotonic_clock_end(started)
  let root : Map[String, Json] = Map([])
  root["protocol"] = Json::string("moongraph-web-v2")
  root["command"] = Json::string("algo")
  root["name"] = Json::string(name)
  root["result"] = Json::object(result)
  root["elapsed_us"] = @json.to_json(elapsed_us)
  root["highlight"] = highlight_json(node_ids, [])
  Json::object(root).stringify(indent=2)
}

fn run_legacy(args : Array[String]) -> Unit {
  if args.length() < 2 {
    println(error_json("usage: moongraph-web-v1 graph | query CYPHER | algo NAME ARGS").stringify())
    return
  }
  let graph = sample_graph()
  match args[1] {
    "graph" => println(graph_json(graph, false).stringify(indent=2))
    "query" => if args.length() >= 3 { println(query_legacy_json(graph, args[2])) } else { println(error_json("query required").stringify()) }
    "algo" => if args.length() >= 4 { println(algo_legacy_json(graph, args[2], args[3])) } else { println(error_json("algorithm arguments required").stringify()) }
    _ => println(error_json("unknown command").stringify())
  }
}

fn run_v2(args : Array[String]) -> Unit {
  if args.length() < 2 {
    println(error_json("usage: moongraph-web-v2 graph | import-csv NODES_CSV EDGES_CSV | import-json GRAPH_JSON | query GRAPH_JSON CYPHER | algo GRAPH_JSON NAME ARGS_JSON").stringify())
    return
  }
  match args[1] {
    "graph" => println(graph_report_json(sample_graph(), [], "graph").stringify(indent=2))
    "import-csv" => {
      if args.length() >= 4 {
        let imported = @importer.import_graph_csv(args[2], args[3])
        println(graph_report_json(imported.graph, imported.errors, "import-csv").stringify(indent=2))
      } else if args.length() == 3 {
        let imported = @importer.import_graph_json(args[2])
        println(graph_report_json(imported.graph, imported.errors, "import-csv").stringify(indent=2))
      } else {
        println(error_json("import-csv requires nodes CSV and edges CSV, or one graph JSON argument").stringify())
      }
    }
    "import-json" => {
      if args.length() >= 3 {
        let imported = @importer.import_graph_json(args[2])
        println(graph_report_json(imported.graph, imported.errors, "import-json").stringify(indent=2))
      } else {
        println(error_json("import-json requires graph JSON").stringify())
      }
    }
    "query" => {
      if args.length() >= 4 {
        let imported = @importer.import_graph_json(args[2])
        if imported.errors.length() > 0 {
          println(error_json("invalid graph: " + imported.errors.join("; ")).stringify())
          return
        }
        println(query_report_json(imported.graph, args[3]))
      } else {
        println(error_json("query requires graph JSON and Cypher").stringify())
      }
    }
    "mutate" => {
      if args.length() >= 4 {
        let imported = @importer.import_graph_json(args[2])
        if imported.errors.length() > 0 {
          println(error_json("invalid graph: " + imported.errors.join("; ")).stringify())
          return
        }
        println(mutate_report_json(imported.graph, args[3]))
      } else {
        println(error_json("mutate requires graph JSON and Cypher").stringify())
      }
    }
    "algo" => {
      if args.length() >= 5 {
        let imported = @importer.import_graph_json(args[2])
        if imported.errors.length() > 0 {
          println(error_json("invalid graph: " + imported.errors.join("; ")).stringify())
          return
        }
        println(algo_report_json(imported.graph, args[3], args[4]))
      } else {
        println(error_json("algo requires graph JSON, name, and arguments JSON").stringify())
      }
    }
    _ => println(error_json("unknown command").stringify())
  }
}
