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

fn value_from_json(json : Json, integer_strings : Bool) -> @core.Value raise ImportError {
  match json {
    Null => @core.Null
    Number(value, ..) => {
      if value >= -9_007_199_254_740_991.0 && value <= 9_007_199_254_740_991.0 {
        let integer = value.to_int64()
        if integer.to_double() == value { return @core.Int(integer) }
      }
      @core.Float(value)
    }
    String(value) => {
      if !integer_strings { return @core.Str(value) }
      let parsed = @string.parse_int64(value) catch { _ => raise invalid("marked integer property is not an Int64 decimal string") }
      if parsed.to_string() != value { raise invalid("marked integer property is not a canonical Int64 decimal string") }
      @core.Int(parsed)
    }
    True => @core.Bool(true)
    False => @core.Bool(false)
    Array(values) => {
      let converted : Array[@core.Value] = []
      for value in values { converted.push(value_from_json(value, integer_strings)) }
      @core.List(converted)
    }
    Object(_) => raise invalid("nested property objects are not supported")
  }
}

fn string_array_field(json : Json?, name : String) -> Array[String] raise ImportError {
  match json {
    None => []
    Some(Array(values)) => {
      let result : Array[String] = []
      for value in values { result.push(string_field(value, name)) }
      result
    }
    Some(_) => raise invalid(name + " must be a string array")
  }
}

fn int_list_indices(json : Json?) -> Map[String, Array[Array[Int]]] raise ImportError {
  match json {
    None => Map([])
    Some(Object(fields)) => {
      let result : Map[String, Array[Array[Int]]] = Map([])
      for entry in fields {
        let paths_json = match entry.1 { Array(values) => values; _ => raise invalid("int_list_indices entries must be arrays") }
        let paths : Array[Array[Int]] = []
        for path_json in paths_json {
          let indices_json = match path_json { Array(values) => values; _ => raise invalid("int_list_indices paths must be arrays") }
          if indices_json.length() == 0 { raise invalid("int_list_indices paths must not be empty") }
          let path : Array[Int] = []
          for index_json in indices_json {
            match index_json {
              Number(value, ..) => {
                let index = value.to_int()
                if index < 0 || index.to_double() != value { raise invalid("int_list_indices must contain non-negative integer indices") }
                path.push(index)
              }
              _ => raise invalid("int_list_indices must contain non-negative integer indices")
            }
          }
          paths.push(path)
        }
        result[entry.0] = paths
      }
      result
    }
    Some(_) => raise invalid("int_list_indices must be an object")
  }
}

fn restore_int_path(value : @core.Value, path : Array[Int], offset : Int) -> @core.Value raise ImportError {
  if offset == path.length() {
    match value {
      @core.Int(_) => value
      @core.Str(text) => {
        let parsed = @string.parse_int64(text) catch { _ => raise invalid("int_list_indices path is not an Int64 decimal string") }
        if parsed.to_string() != text { raise invalid("int_list_indices path is not a canonical Int64 decimal string") }
        @core.Int(parsed)
      }
      _ => raise invalid("int_list_indices path does not point to an integer")
    }
  } else {
    match value {
      @core.List(values) => {
        let index = path[offset]
        if index < 0 || index >= values.length() { raise invalid("int_list_indices path is out of range") }
        values[index] = restore_int_path(values[index], path, offset + 1)
        value
      }
      _ => raise invalid("int_list_indices path does not point to a list")
    }
  }
}

fn props_from_json(
  json : Json,
  int_props : Json?,
  int_list_props : Json?,
  list_indices : Json?,
) -> @hashmap.HashMap[String, @core.Value] raise ImportError {
  match json {
    Object(fields) => {
      let int_names = string_array_field(int_props, "int_props")
      let int_list_names = string_array_field(int_list_props, "int_list_props")
      let indexed_paths = int_list_indices(list_indices)
      for name in int_names {
        if !fields.contains(name) { raise invalid("unknown int_props entry: " + name) }
      }
      for name in int_list_names {
        if !fields.contains(name) { raise invalid("unknown int_list_props entry: " + name) }
      }
      for entry in indexed_paths {
        if !fields.contains(entry.0) { raise invalid("unknown int_list_indices entry: " + entry.0) }
      }
      let props : @hashmap.HashMap[String, @core.Value] = @hashmap.HashMap([])
      for entry in fields {
        let integer_strings = int_names.contains(entry.0) || int_list_names.contains(entry.0)
        let mut converted = value_from_json(entry.1, integer_strings)
        match indexed_paths.get(entry.0) {
          Some(paths) => {
            for path in paths { converted = restore_int_path(converted, path, 0) }
          }
          None => ()
        }
        props.set(entry.0, converted)
      }
      props
    }
    _ => raise invalid("properties must be a JSON object")
  }
}

fn props_from_text(text : String) -> @hashmap.HashMap[String, @core.Value] raise ImportError {
  if text == "" { return @hashmap.HashMap([]) }
  let json = @json.parse(text) catch { _ => raise invalid("invalid properties JSON") }
  props_from_json(json, None, None, None)
}

fn id_from_json(json : Json, name : String) -> Int64 raise ImportError {
  match json {
    Number(value, ..) => {
      if value < -9_007_199_254_740_991.0 || value > 9_007_199_254_740_991.0 {
        raise invalid(name + " must be an Int64 decimal string")
      }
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
  let props = match fields.get("props") {
    Some(value) => props_from_json(value, fields.get("int_props"), fields.get("int_list_props"), fields.get("int_list_indices"))
    None => @hashmap.HashMap([])
  }
  graph.add_node_with_id(id, labels, props)
}

fn add_json_edge(graph : @core.Graph, json : Json) -> Unit raise ImportError {
  let fields = object_fields(json, "edge")
  let id = id_from_json(match fields.get("id") { Some(value) => value; None => raise invalid("edge id is required") }, "edge id")
  let from = id_from_json(match fields.get("from") { Some(value) => value; None => raise invalid("edge from is required") }, "edge from")
  let to = id_from_json(match fields.get("to") { Some(value) => value; None => raise invalid("edge to is required") }, "edge to")
  let kind = string_field(match fields.get("kind") { Some(value) => value; None => raise invalid("edge kind is required") }, "edge kind")
  if graph.edges.contains(id) { raise invalid("duplicate edge id: " + id.to_string()) }
  let props = match fields.get("props") {
    Some(value) => props_from_json(value, fields.get("int_props"), fields.get("int_list_props"), fields.get("int_list_indices"))
    None => @hashmap.HashMap([])
  }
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
