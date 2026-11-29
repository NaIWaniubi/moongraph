pub(all) suberror ImportError {
  Invalid(String)
} derive(Eq, Debug)

pub impl Show for ImportError with fn output(self : ImportError, logger : &Logger) -> Unit {
  match self {
    Invalid(message) => logger.write_string(message)
  }
}

pub(all) struct ImportResult {
  graph : @core.Graph
  errors : Array[String]
} derive(Debug)

fn invalid(message : String) -> ImportError {
  ImportError::Invalid(message)
}

fn value_from_json(json : Json) -> @core.Value raise ImportError {
  match json {
    Null => @core.Null
    Number(value, ..) => @core.Float(value)
    String(value) => @core.Str(value)
    True => @core.Bool(true)
    False => @core.Bool(false)
    Array(values) => {
      let converted : Array[@core.Value] = []
      for value in values { converted.push(value_from_json(value)) }
      @core.List(converted)
    }
    Object(_) => raise invalid("nested property objects are not supported")
  }
}

fn props_from_json(json : Json) -> @hashmap.HashMap[String, @core.Value] raise ImportError {
  match json {
    Object(fields) => {
      let props : @hashmap.HashMap[String, @core.Value] = @hashmap.HashMap([])
      for entry in fields { props.set(entry.0, value_from_json(entry.1)) }
      props
    }
    _ => raise invalid("properties must be a JSON object")
  }
}

fn props_from_text(text : String) -> @hashmap.HashMap[String, @core.Value] raise ImportError {
  if text == "" { return @hashmap.HashMap([]) }
  let json = @json.parse(text) catch { _ => raise invalid("invalid properties JSON") }
  props_from_json(json)
}

fn id_from_json(json : Json, name : String) -> Int64 raise ImportError {
  match json {
    Number(value, ..) => {
      let id = value.to_int64()
      if id.to_double() != value { raise invalid(name + " must be an integer") }
      id
    }
    String(value) => @string.parse_int64(value) catch { _ => raise invalid(name + " must be an integer") }
    _ => raise invalid(name + " must be an integer")
  }
}

fn string_field(json : Json, name : String) -> String raise ImportError {
  match json { String(value) => value; _ => raise invalid(name + " must be a string") }
}

fn labels_from_json(json : Json?) -> Array[String] raise ImportError {
  match json {
    None => []
    Some(String(value)) => if value == "" { [] } else { value.split("|").map(fn(label) { label.to_owned() }).to_array() }
    Some(Array(values)) => {
      let labels : Array[String] = []
      for value in values { labels.push(string_field(value, "label")) }
      labels
    }
    Some(_) => raise invalid("labels must be a string or string array")
  }
}

fn object_fields(json : Json, name : String) -> Map[String, Json] raise ImportError {
  match json { Object(fields) => fields; _ => raise invalid(name + " must be a JSON object") }
}

fn array_field(json : Json, name : String) -> Array[Json] raise ImportError {
  match json { Array(values) => values; _ => raise invalid(name + " must be a JSON array") }
}

fn add_json_node(graph : @core.Graph, json : Json) -> Unit raise ImportError {
  let fields = object_fields(json, "node")
  let id_json = match fields.get("id") { Some(value) => value; None => raise invalid("node id is required") }
  let id = id_from_json(id_json, "node id")
  if graph.nodes.contains(id) { raise invalid("duplicate node id: " + id.to_string()) }
  let labels = labels_from_json(fields.get("labels"))
  let props = match fields.get("props") { Some(value) => props_from_json(value); None => @hashmap.HashMap([]) }
  graph.add_node_with_id(id, labels, props)
}

fn add_json_edge(graph : @core.Graph, json : Json) -> Unit raise ImportError {
  let fields = object_fields(json, "edge")
  let id = id_from_json(match fields.get("id") { Some(value) => value; None => raise invalid("edge id is required") }, "edge id")
  let from = id_from_json(match fields.get("from") { Some(value) => value; None => raise invalid("edge from is required") }, "edge from")
  let to = id_from_json(match fields.get("to") { Some(value) => value; None => raise invalid("edge to is required") }, "edge to")
  let kind = string_field(match fields.get("kind") { Some(value) => value; None => raise invalid("edge kind is required") }, "edge kind")
  if graph.edges.contains(id) { raise invalid("duplicate edge id: " + id.to_string()) }
  let props = match fields.get("props") { Some(value) => props_from_json(value); None => @hashmap.HashMap([]) }
  graph.add_edge_with_id(id, from, to, kind, props) catch { error => raise invalid(error.to_string()) }
}

pub fn import_graph_json(text : String) -> ImportResult {
  let graph = @core.Graph::new()
  let errors : Array[String] = []
  let json = @json.parse(text) catch { _ =>
    {
      errors.push("invalid graph JSON")
      return ImportResult::{ graph, errors }
    }
  }
  let fields = object_fields(json, "graph") catch { error =>
    {
      errors.push(error.to_string())
      return ImportResult::{ graph, errors }
    }
  }
  let nodes = array_field(match fields.get("nodes") { Some(value) => value; None => Json::null() }, "nodes") catch { error =>
    {
      errors.push(error.to_string())
      return ImportResult::{ graph, errors }
    }
  }
  let edges = array_field(match fields.get("edges") { Some(value) => value; None => Json::null() }, "edges") catch { error =>
    {
      errors.push(error.to_string())
      return ImportResult::{ graph, errors }
    }
  }
  for node in nodes { add_json_node(graph, node) catch { error => errors.push("node: " + error.to_string()) } }
  for edge in edges { add_json_edge(graph, edge) catch { error => errors.push("edge: " + error.to_string()) } }
  ImportResult::{ graph, errors }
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

fn labels_from_csv(text : String) -> Array[String] {
  if text == "" { [] } else { text.split("|").map(fn(label) { label.to_owned() }).to_array() }
}

fn add_csv_node(graph : @core.Graph, fields : Array[String]) -> Unit raise ImportError {
  if fields.length() != 3 { raise invalid("node row must have 3 fields") }
  let id = @string.parse_int64(fields[0]) catch { _ => raise invalid("invalid node id") }
  if graph.nodes.contains(id) { raise invalid("duplicate node id: " + id.to_string()) }
  let labels = labels_from_csv(fields[1])
  let props = props_from_text(fields[2])
  graph.add_node_with_id(id, labels, props)
}

fn add_csv_edge(graph : @core.Graph, fields : Array[String]) -> Unit raise ImportError {
  if fields.length() != 5 { raise invalid("edge row must have 5 fields") }
  let id = @string.parse_int64(fields[0]) catch { _ => raise invalid("invalid edge id") }
  let from = @string.parse_int64(fields[1]) catch { _ => raise invalid("invalid edge source") }
  let to = @string.parse_int64(fields[2]) catch { _ => raise invalid("invalid edge target") }
  if graph.edges.contains(id) { raise invalid("duplicate edge id: " + id.to_string()) }
  let props = props_from_text(fields[4])
  graph.add_edge_with_id(id, from, to, fields[3], props) catch { error => raise invalid(error.to_string()) }
}

pub fn import_graph_csv(nodes_text : String, edges_text : String) -> ImportResult {
  let graph = @core.Graph::new()
  let errors : Array[String] = []
  let mut node_line = 0
  for line in nodes_text.split("\n") {
    node_line += 1
    let text = line.trim().to_owned()
    if text == "" { continue }
    let fields = split_fields(text, 3)
    if fields.length() > 0 && fields[0] == "id" { continue }
    add_csv_node(graph, fields) catch { error => errors.push("nodes line " + node_line.to_string() + ": " + error.to_string()) }
  }
  let mut edge_line = 0
  for line in edges_text.split("\n") {
    edge_line += 1
    let text = line.trim().to_owned()
    if text == "" { continue }
    let fields = split_fields(text, 5)
    if fields.length() > 0 && fields[0] == "id" { continue }
    add_csv_edge(graph, fields) catch { error => errors.push("edges line " + edge_line.to_string() + ": " + error.to_string()) }
  }
  ImportResult::{ graph, errors }
}

pub extend ImportError with Eq::{equal, not_equal}
pub extend ImportError with @debug.Debug::{to_repr}
pub extend ImportError with Show::{to_string, output}
pub extend ImportResult with @debug.Debug::{to_repr}
