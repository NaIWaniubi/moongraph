fn[T] fail(message : String) -> T {
  let fields : Map[String, Json] = Map([])
  fields["error"] = Json::string(message)
  println(Json::object(fields).stringify())
  @sys.exit(2)
  abort("unreachable")
}

fn option(args : Array[String], name : String) -> String? {
  for i in 0..<args.length() {
    if args[i] == name && i + 1 < args.length() { return Some(args[i + 1]) }
  }
  None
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

fn parse_value(json : Json) -> @core.Value {
  match json {
    Null => @core.Null
    Number(value, ..) => @core.Float(value)
    String(value) => @core.Str(value)
    True => @core.Bool(true)
    False => @core.Bool(false)
    Array(values) => @core.List(values.map(parse_value))
    Object(fields) => {
      let props : @hashmap.HashMap[String, @core.Value] = @hashmap.HashMap([])
      for entry in fields { props.set(entry.0, parse_value(entry.1)) }
      @core.List([])
    }
  }
}

fn parse_props(text : String) -> @hashmap.HashMap[String, @core.Value] {
  if text == "" { return @hashmap.HashMap([]) }
  let json = @json.parse(text) catch { _ => fail("invalid properties JSON") }
  match json {
    Object(fields) => {
      let props : @hashmap.HashMap[String, @core.Value] = @hashmap.HashMap([])
      for entry in fields { props.set(entry.0, parse_value(entry.1)) }
      props
    }
    _ => fail("properties must be a JSON object")
  }
}

fn chars_to_string(chars : ArrayView[Char]) -> String {
  let out = StringBuilder::StringBuilder()
  out.write_iter(chars.iter())
  out.to_string()
}

fn clean_field(text : String) -> String {
  let trimmed = text.trim().to_owned()
  if trimmed.length() >= 2 && trimmed.has_prefix("\"") && trimmed.has_suffix("\"") {
    let chars = trimmed.to_array()
    let out : Array[Char] = []
    let mut i = 1
    while i < chars.length() - 1 {
      if chars[i] == '"' && i + 1 < chars.length() - 1 && chars[i + 1] == '"' {
        out.push('"')
        i += 2
      } else {
        out.push(chars[i])
        i += 1
      }
    }
    chars_to_string(out)
  } else {
    trimmed
  }
}

fn split_fields(line : String, count : Int) -> Array[String] {
  let chars = line.to_array()
  let fields : Array[String] = []
  let mut start = 0
  for i in 0..<chars.length() {
    if chars[i] == ',' && fields.length() < count - 1 {
      fields.push(clean_field(chars_to_string(chars[start:i])))
      start = i + 1
    }
  }
  fields.push(clean_field(chars_to_string(chars[start:])))
  fields
}

fn load_graph(dir : String) -> @core.Graph {
  let snapshot = dir + "/snapshot.bin"
  let graph = if @fs.path_exists(snapshot) {
    let data = @fs.read_file_to_bytes(snapshot) catch { _ => fail("cannot read snapshot") }
    @storage.decode_snapshot(data) catch { error => fail(error.to_string()) }
  } else {
    @core.Graph::new()
  }
  let wal = dir + "/wal.bin"
  if @fs.path_exists(wal) {
    let data = @fs.read_file_to_bytes(wal) catch { _ => fail("cannot read WAL") }
    let recovery = @storage.recover_wal(data)
    for entry in recovery.graph.nodes { graph.add_node_with_id(entry.0, entry.1.labels, entry.1.props) }
    for entry in recovery.graph.edges {
      let _ = graph.add_edge_with_id(entry.0, entry.1.from, entry.1.to, entry.1.kind, entry.1.props) catch { _ => () }
    }
  }
  graph
}

fn command_import(args : Array[String]) -> Unit {
  let dir = match option(args, "--db") { Some(value) => value; None => fail("--db is required") }
  let nodes_path = match option(args, "--nodes") { Some(value) => value; None => fail("--nodes is required") }
  let edges_path = match option(args, "--edges") { Some(value) => value; None => fail("--edges is required") }
  let nodes_text = @fs.read_file_to_string(nodes_path) catch { _ => fail("cannot read nodes CSV") }
  let edges_text = @fs.read_file_to_string(edges_path) catch { _ => fail("cannot read edges CSV") }
  let graph = @core.Graph::new()
  let wal : Array[Byte] = []
  for line in nodes_text.split("\n") {
    let text = line.trim().to_owned()
    if text == "" { continue }
    let fields = split_fields(text, 3)
    if fields.length() != 3 { fail("invalid node CSV row") }
    if fields[0] == "id" { continue }
    let id = @string.parse_int64(fields[0]) catch { _ => fail("invalid node id") }
    let labels = fields[1].split("|").map(fn(label) { label.to_owned() }).to_array()
    let props = parse_props(fields[2])
    graph.add_node_with_id(id, labels, props)
    let entry = @storage.encode_wal_entry(@storage.AddNode(id, labels, props))
    for byte in entry.iter() { wal.push(byte) }
  }
  for line in edges_text.split("\n") {
    let text = line.trim().to_owned()
    if text == "" { continue }
    let fields = split_fields(text, 5)
    if fields.length() != 5 { fail("invalid edge CSV row") }
    if fields[0] == "id" { continue }
    let id = @string.parse_int64(fields[0]) catch { _ => fail("invalid edge id") }
    let from = @string.parse_int64(fields[1]) catch { _ => fail("invalid edge source") }
    let to = @string.parse_int64(fields[2]) catch { _ => fail("invalid edge target") }
    let props = parse_props(fields[4])
    let _ = graph.add_edge_with_id(id, from, to, fields[3], props) catch { error => fail(error.to_string()) }
    let entry = @storage.encode_wal_entry(@storage.AddEdge(id, from, to, fields[3], props))
    for byte in entry.iter() { wal.push(byte) }
  }
  if !@fs.path_exists(dir) { @fs.create_dir(dir) catch { _ => fail("cannot create database directory") } }
  @fs.write_bytes_to_file(dir + "/snapshot.bin", @storage.encode_snapshot(graph)) catch { _ => fail("cannot write snapshot") }
  @fs.write_bytes_to_file(dir + "/wal.bin", Bytes::from_array(wal[:])) catch { _ => fail("cannot write WAL") }
  let (nodes, edges) = graph.counts()
  let result : Map[String, Json] = Map([])
  result["nodes"] = @json.to_json(nodes)
  result["edges"] = @json.to_json(edges)
  result["db"] = Json::string(dir)
  println(Json::object(result).stringify(indent=2))
}

fn rows_json(rows : Array[@cypher.Row]) -> Json {
  let columns = if rows.length() > 0 { rows[0].columns } else { [] }
  let values = rows.map(fn(row) { Json::array(row.values.map(value_json)) })
  let result : Map[String, Json] = Map([])
  result["columns"] = Json::array(columns.map(Json::string))
  result["rows"] = Json::array(values)
  Json::object(result)
}

fn command_query(args : Array[String]) -> Unit {
  let dir = match option(args, "--db") { Some(value) => value; None => fail("--db is required") }
  let query = match option(args, "--query") { Some(value) => value; None => fail("--query is required") }
  let graph = load_graph(dir)
  let clauses = @cypher.parse_cypher(query) catch { error => fail(error.to_string()) }
  if args.contains("--explain") {
    let plan = @cypher.explain(graph, clauses)
    let result : Map[String, Json] = Map([])
    result["steps"] = Json::array(plan.steps.map(Json::string))
    result["estimated_rows"] = @json.to_json(plan.estimated_rows)
    result["index_used"] = @json.to_json(plan.index_used)
    println(Json::object(result).stringify(indent=2))
    return
  }
  let rows = @cypher.execute(graph, clauses) catch { error => fail(error.to_string()) }
  println(rows_json(rows).stringify(indent=2))
}


fn command_exec(args : Array[String]) -> Unit {
  let dir = match option(args, "--db") { Some(value) => value; None => fail("--db is required") }
  let query = match option(args, "--query") { Some(value) => value; None => fail("--query is required") }
  let graph = load_graph(dir)
  let clauses = @cypher.parse_cypher(query) catch { error => fail(error.to_string()) }
  let rows = @cypher.execute(graph, clauses) catch { error => fail(error.to_string()) }
  if !@fs.path_exists(dir) { @fs.create_dir(dir) catch { _ => fail("cannot create database directory") } }
  @fs.write_bytes_to_file(dir + "/snapshot.bin", @storage.encode_snapshot(graph)) catch { _ => fail("cannot write snapshot") }
  @fs.write_bytes_to_file(dir + "/wal.bin", @storage.encode_graph_wal(graph)) catch { _ => fail("cannot write WAL") }
  let (nodes, edges) = graph.counts()
  let result = rows_json(rows)
  let fields = match result {
    Object(fields) => fields
    _ => Map([])
  }
  fields["nodes"] = @json.to_json(nodes)
  fields["edges"] = @json.to_json(edges)
  fields["db"] = Json::string(dir)
  println(Json::object(fields).stringify(indent=2))
}

fn command_algo(args : Array[String]) -> Unit {
  let dir = match option(args, "--db") { Some(value) => value; None => fail("--db is required") }
  let name = match option(args, "--name") { Some(value) => value; None => fail("--name is required") }
  let graph = load_graph(dir)
  let result : Map[String, Json] = Map([])
  match name {
    "pagerank" => {
      let iterations = @string.parse_int(match option(args, "--iterations") { Some(value) => value; None => "20" }) catch { _ => 20 }
      let ranks = @algo.pagerank(graph, 0.85, iterations)
      let values = ranks.to_array().map(fn(entry) {
        let fields : Map[String, Json] = Map([])
        fields["id"] = @json.to_json(entry.0)
        fields["rank"] = @json.to_json(entry.1)
        Json::object(fields)
      })
      result["ranks"] = Json::array(values)
    }
    "bfs" | "dfs" => {
      let start = @string.parse_int64(match option(args, "--start") { Some(value) => value; None => fail("--start is required") }) catch { _ => fail("invalid start") }
      let order = if name == "bfs" {
        @algo.bfs(graph, start)
      } else {
        @algo.dfs(graph, start) catch { error => fail(error.to_string()) }
      }
      result["order"] = Json::array(order.map(fn(id) { @json.to_json(id) }))
    }
    "shortest" => {
      let start = @string.parse_int64(match option(args, "--start") { Some(value) => value; None => fail("--start is required") }) catch { _ => fail("invalid start") }
      let goal = @string.parse_int64(match option(args, "--goal") { Some(value) => value; None => fail("--goal is required") }) catch { _ => fail("invalid goal") }
      match @algo.shortest_path(graph, start, goal) {
        Some(path) => result["path"] = Json::array(path.map(fn(id) { @json.to_json(id) }))
        None => result["path"] = Json::null()
      }
    }
    "components" => {
      let components = @algo.connected_components(graph)
      result["components"] = Json::array(components.map(fn(component) { Json::array(component.map(fn(id) { @json.to_json(id) })) }))
    }
    _ => fail("unknown algorithm")
  }
  println(Json::object(result).stringify(indent=2))
}

fn command_bench(args : Array[String]) -> Unit {
  let nodes = @string.parse_int(match option(args, "--nodes") { Some(value) => value; None => "100000" }) catch { _ => fail("invalid node count") }
  let edges = @string.parse_int(match option(args, "--edges") { Some(value) => value; None => "1000000" }) catch { _ => fail("invalid edge count") }
  if nodes <= 0 || edges < 0 { fail("invalid graph size") }
  let graph = @core.Graph::new()
  let clock = @bench.monotonic_clock_start()
  for i in 0..<nodes { let _ = graph.add_node(["N"], @hashmap.HashMap([("i", @core.Int(i.to_int64()))])) }
  for i in 0..<edges {
    let from = (i % nodes).to_int64()
    let to = ((i + 1) % nodes).to_int64()
    let _ = graph.add_edge(from, to, "E", @hashmap.HashMap([])) catch { _ => 0L }
  }
  let build_us = @bench.monotonic_clock_end(clock)
  let rank_clock = @bench.monotonic_clock_start()
  let ranks = @algo.pagerank(graph, 0.85, 10)
  let rank_us = @bench.monotonic_clock_end(rank_clock)
  let result : Map[String, Json] = Map([])
  result["nodes"] = @json.to_json(nodes)
  result["edges"] = @json.to_json(edges)
  result["build_us"] = @json.to_json(build_us)
  result["pagerank_us"] = @json.to_json(rank_us)
  let mut rank_sum = 0.0
  for value in ranks.values() { rank_sum += value }
  result["rank_sum"] = @json.to_json(rank_sum)
  println(Json::object(result).stringify(indent=2))
}

fn command_wal(args : Array[String]) -> Unit {
  let dir = match option(args, "--db") { Some(value) => value; None => fail("--db is required") }
  let path = dir + "/wal.bin"
  let data = @fs.read_file_to_bytes(path) catch { _ => fail("cannot read WAL") }
  let recovery = @storage.recover_wal(data)
  let (nodes, edges) = recovery.graph.counts()
  let result : Map[String, Json] = Map([])
  result["valid_bytes"] = @json.to_json(recovery.valid_bytes)
  result["nodes"] = @json.to_json(nodes)
  result["edges"] = @json.to_json(edges)
  result["stop"] = Json::string(match recovery.stop { @storage.Complete => "complete"; @storage.Truncated => "truncated"; @storage.Checksum => "checksum"; @storage.Invalid => "invalid" })
  println(Json::object(result).stringify(indent=2))
}

fn main {
  let args = @env.args()
  if args.length() < 2 { fail("usage: moongraph import|query|exec|algo|bench|wal ..."); return }
  match args[1] {
    "import" => command_import(args)
    "query" => command_query(args)
    "exec" => command_exec(args)
    "algo" => command_algo(args)
    "bench" => command_bench(args)
    "wal" => command_wal(args)
    "--help" | "-h" => println("moongraph import|query|exec|algo|bench|wal")
    _ => fail("unknown command: " + args[1])
  }
}
