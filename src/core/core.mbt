pub(all) enum Value {
  Null
  Int(Int64)
  Float(Double)
  Bool(Bool)
  Str(String)
  List(Array[Value])
} derive(Eq, Debug)

pub(all) struct Node {
  id : Int64
  labels : Array[String]
  props : @hashmap.HashMap[String, Value]
} derive(Eq, Debug)

pub(all) struct Edge {
  id : Int64
  from : Int64
  to : Int64
  kind : String
  props : @hashmap.HashMap[String, Value]
} derive(Eq, Debug)

pub(all) suberror GraphError {
  NodeNotFound(Int64)
  EdgeNotFound(Int64)
  InvalidPath
} derive(Eq, Debug)

pub impl Show for GraphError with fn output(self : GraphError, logger : &Logger) -> Unit {
  match self {
    NodeNotFound(id) => { logger.write_string("node not found: "); logger.write_string(id.to_string()) }
    EdgeNotFound(id) => { logger.write_string("edge not found: "); logger.write_string(id.to_string()) }
    InvalidPath => logger.write_string("invalid graph path")
  }
}

pub(all) struct Graph {
  mut nodes : @hashmap.HashMap[Int64, Node]
  mut edges : @hashmap.HashMap[Int64, Edge]
  mut edge_order : Array[Int64]
  mut outgoing : @hashmap.HashMap[Int64, Array[Int64]]
  mut incoming : @hashmap.HashMap[Int64, Array[Int64]]
  mut label_index : @hashmap.HashMap[String, Array[Int64]]
  mut kind_index : @hashmap.HashMap[String, Array[Int64]]
  mut property_index : @hashmap.HashMap[String, Array[Int64]]
  mut next_node_id : Int64
  mut next_edge_id : Int64
} derive(Debug)

pub fn Value::type_name(self : Value) -> String {
  match self {
    Null => "null"
    Int(_) => "integer"
    Float(_) => "float"
    Bool(_) => "boolean"
    Str(_) => "string"
    List(_) => "list"
  }
}

pub fn Value::display(self : Value) -> String {
  match self {
    Null => "null"
    Int(value) => value.to_string()
    Float(value) => value.to_string()
    Bool(value) => if value { "true" } else { "false" }
    Str(value) => value
    List(values) => "[" + values.map(fn(value) { value.display() }).join(", ") + "]"
  }
}

pub fn Value::as_int(self : Value) -> Int64 raise GraphError {
  match self { Int(value) => value; Float(value) => value.to_int64(); _ => raise GraphError::InvalidPath }
}

pub fn Value::as_float(self : Value) -> Double raise GraphError {
  match self { Float(value) => value; Int(value) => value.to_double(); _ => raise GraphError::InvalidPath }
}

pub fn Value::as_str(self : Value) -> String raise GraphError {
  match self { Str(value) => value; _ => raise GraphError::InvalidPath }
}

pub fn Value::as_bool(self : Value) -> Bool raise GraphError {
  match self { Bool(value) => value; _ => raise GraphError::InvalidPath }
}

pub fn Value::index_key(self : Value) -> String {
  match self {
    Null => "n"
    Int(value) => "i" + value.to_string()
    Float(value) => "f" + value.to_string()
    Bool(value) => if value { "b1" } else { "b0" }
    Str(value) => "s" + value.length().to_string() + ":" + value
    List(values) => "l" + values.length().to_string() + ":" + values.map(fn(value) { value.index_key() }).join(",")
  }
}

pub fn compare_values(left : Value, right : Value) -> Int {
  match (left, right) {
    (Null, Null) => 0
    (Null, _) => -1
    (_, Null) => 1
    (Int(a), Int(b)) => if a < b { -1 } else if a > b { 1 } else { 0 }
    (Float(a), Float(b)) => if a < b { -1 } else if a > b { 1 } else { 0 }
    (Int(a), Float(b)) => compare_values(Float(a.to_double()), Float(b))
    (Float(a), Int(b)) => compare_values(Float(a), Float(b.to_double()))
    (Bool(a), Bool(b)) => if a == b { 0 } else if a { 1 } else { -1 }
    (Str(a), Str(b)) => a.lexical_compare(b)
    (List(a), List(b)) => {
      let mut i = 0
      while i < a.length() && i < b.length() {
        let order = compare_values(a[i], b[i])
        if order != 0 { return order }
        i += 1
      }
      if a.length() == b.length() { 0 } else if a.length() < b.length() { -1 } else { 1 }
    }
    _ => {
      let a = left.type_name()
      let b = right.type_name()
      if a < b { -1 } else if a > b { 1 } else { 0 }
    }
  }
}

fn property_key(label : String, prop : String, value : Value) -> String {
  label.length().to_string() + ":" + label + prop.length().to_string() + ":" + prop + value.index_key()
}

pub fn Graph::new() -> Graph {
  {
    nodes: @hashmap.HashMap([]),
    edges: @hashmap.HashMap([]),
    edge_order: [],
    outgoing: @hashmap.HashMap([]),
    incoming: @hashmap.HashMap([]),
    label_index: @hashmap.HashMap([]),
    kind_index: @hashmap.HashMap([]),
    property_index: @hashmap.HashMap([]),
    next_node_id: 1L,
    next_edge_id: 1L,
  }
}

pub fn Graph::add_node(self : Graph, labels : Array[String], props : @hashmap.HashMap[String, Value]) -> Int64 {
  let id = self.next_node_id
  self.next_node_id += 1L
  let node = Node::{ id, labels, props }
  self.nodes.set(id, node)
  self.outgoing.set(id, [])
  self.incoming.set(id, [])
  for label in labels {
    let ids = match self.label_index.get(label) { Some(ids) => ids; None => { let ids : Array[Int64] = []; ids } }
    ids.push(id)
    self.label_index.set(label, ids)
    for entry in props {
      let key = property_key(label, entry.0, entry.1)
      let ids = match self.property_index.get(key) { Some(ids) => ids; None => { let ids : Array[Int64] = []; ids } }
      ids.push(id)
      self.property_index.set(key, ids)
    }
  }
  id
}

pub fn Graph::add_node_with_id(self : Graph, id : Int64, labels : Array[String], props : @hashmap.HashMap[String, Value]) -> Unit {
  if self.nodes.contains(id) { return }
  let node = Node::{ id, labels, props }
  self.nodes.set(id, node)
  self.outgoing.set(id, [])
  self.incoming.set(id, [])
  if id >= self.next_node_id { self.next_node_id = id + 1L }
  for label in labels {
    let ids = match self.label_index.get(label) { Some(ids) => ids; None => { let ids : Array[Int64] = []; ids } }
    ids.push(id)
    self.label_index.set(label, ids)
    for entry in props {
      let key = property_key(label, entry.0, entry.1)
      let ids = match self.property_index.get(key) { Some(ids) => ids; None => { let ids : Array[Int64] = []; ids } }
      ids.push(id)
      self.property_index.set(key, ids)
    }
  }
}

pub fn Graph::add_edge(self : Graph, from : Int64, to : Int64, kind : String, props : @hashmap.HashMap[String, Value]) -> Int64 raise GraphError {
  if !self.nodes.contains(from) { raise NodeNotFound(from) }
  if !self.nodes.contains(to) { raise NodeNotFound(to) }
  let id = self.next_edge_id
  self.next_edge_id += 1L
  let edge = Edge::{ id, from, to, kind, props }
  self.edges.set(id, edge)
  self.edge_order.push(id)
  let out = match self.outgoing.get(from) { Some(edges) => edges; None => { let edges : Array[Int64] = []; edges } }
  out.push(id)
  self.outgoing.set(from, out)
  let inc = match self.incoming.get(to) { Some(edges) => edges; None => { let edges : Array[Int64] = []; edges } }
  inc.push(id)
  self.incoming.set(to, inc)
  let ids = match self.kind_index.get(kind) { Some(ids) => ids; None => { let ids : Array[Int64] = []; ids } }
  ids.push(id)
  self.kind_index.set(kind, ids)
  id
}

pub fn Graph::add_edge_with_id(self : Graph, id : Int64, from : Int64, to : Int64, kind : String, props : @hashmap.HashMap[String, Value]) -> Unit raise GraphError {
  if !self.nodes.contains(from) { raise NodeNotFound(from) }
  if !self.nodes.contains(to) { raise NodeNotFound(to) }
  if self.edges.contains(id) { return }
  let edge = Edge::{ id, from, to, kind, props }
  self.edges.set(id, edge)
  self.edge_order.push(id)
  if id >= self.next_edge_id { self.next_edge_id = id + 1L }
  let out = match self.outgoing.get(from) { Some(edges) => edges; None => { let edges : Array[Int64] = []; edges } }
  out.push(id)
  self.outgoing.set(from, out)
  let inc = match self.incoming.get(to) { Some(edges) => edges; None => { let edges : Array[Int64] = []; edges } }
  inc.push(id)
  self.incoming.set(to, inc)
  let ids = match self.kind_index.get(kind) { Some(ids) => ids; None => { let ids : Array[Int64] = []; ids } }
  ids.push(id)
  self.kind_index.set(kind, ids)
}

pub fn Graph::node(self : Graph, id : Int64) -> Node raise GraphError {
  match self.nodes.get(id) { Some(node) => node; None => raise NodeNotFound(id) }
}

pub fn Graph::edge(self : Graph, id : Int64) -> Edge raise GraphError {
  match self.edges.get(id) { Some(edge) => edge; None => raise EdgeNotFound(id) }
}

pub fn Graph::nodes_with_label(self : Graph, label : String) -> Array[Int64] {
  match self.label_index.get(label) { Some(ids) => ids; None => [] }
}

pub fn Graph::edges_with_kind(self : Graph, kind : String) -> Array[Int64] {
  match self.kind_index.get(kind) { Some(ids) => ids; None => [] }
}

pub fn Graph::nodes_with_property(self : Graph, label : String, prop : String, value : Value) -> Array[Int64] {
  match self.property_index.get(property_key(label, prop, value)) { Some(ids) => ids; None => [] }
}

pub fn Graph::out_edges(self : Graph, id : Int64) -> Array[Int64] {
  match self.outgoing.get(id) { Some(ids) => ids; None => [] }
}

pub fn Graph::in_edges(self : Graph, id : Int64) -> Array[Int64] {
  match self.incoming.get(id) { Some(ids) => ids; None => [] }
}

pub fn Graph::counts(self : Graph) -> (Int, Int) {
  (self.nodes.length(), self.edges.length())
}


fn remove_id(ids : Array[Int64], target : Int64) -> Array[Int64] {
  ids.filter(fn(id) { id != target })
}

pub fn Graph::set_node_prop(self : Graph, id : Int64, key : String, value : Value) -> Unit raise GraphError {
  let node = self.node(id)
  node.props.set(key, value)
  for label in node.labels {
    let index_key = property_key(label, key, value)
    let ids = match self.property_index.get(index_key) {
      Some(ids) => ids
      None => { let ids : Array[Int64] = []; ids }
    }
    if !ids.contains(id) { ids.push(id) }
    self.property_index.set(index_key, ids)
  }
}

pub fn Graph::set_edge_prop(self : Graph, id : Int64, key : String, value : Value) -> Unit raise GraphError {
  let edge = self.edge(id)
  edge.props.set(key, value)
}

pub fn Graph::has_edges(self : Graph, id : Int64) -> Bool {
  self.out_edges(id).length() > 0 || self.in_edges(id).length() > 0
}

pub fn Graph::remove_edge(self : Graph, id : Int64) -> Unit raise GraphError {
  let edge = self.edge(id)
  self.edges.remove(id)
  self.edge_order = remove_id(self.edge_order, id)
  match self.outgoing.get(edge.from) {
    Some(ids) => self.outgoing.set(edge.from, remove_id(ids, id))
    None => ()
  }
  match self.incoming.get(edge.to) {
    Some(ids) => self.incoming.set(edge.to, remove_id(ids, id))
    None => ()
  }
  match self.kind_index.get(edge.kind) {
    Some(ids) => self.kind_index.set(edge.kind, remove_id(ids, id))
    None => ()
  }
}

pub fn Graph::remove_node(self : Graph, id : Int64) -> Unit raise GraphError {
  let node = self.node(id)
  let incident : Array[Int64] = []
  for edge_id in self.out_edges(id) { incident.push(edge_id) }
  for edge_id in self.in_edges(id) {
    if !incident.contains(edge_id) { incident.push(edge_id) }
  }
  for edge_id in incident {
    if self.edges.contains(edge_id) {
      self.remove_edge(edge_id) catch { _ => () }
    }
  }
  self.nodes.remove(id)
  self.outgoing.remove(id)
  self.incoming.remove(id)
  for label in node.labels {
    match self.label_index.get(label) {
      Some(ids) => self.label_index.set(label, remove_id(ids, id))
      None => ()
    }
    for entry in node.props {
      let index_key = property_key(label, entry.0, entry.1)
      match self.property_index.get(index_key) {
        Some(ids) => self.property_index.set(index_key, remove_id(ids, id))
        None => ()
      }
    }
  }
}

pub extend Value with Eq::{equal, not_equal}
pub extend Value with @debug.Debug::{to_repr}
pub extend Node with Eq::{equal, not_equal}
pub extend Node with @debug.Debug::{to_repr}
pub extend Edge with Eq::{equal, not_equal}
pub extend Edge with @debug.Debug::{to_repr}
pub extend GraphError with Eq::{equal, not_equal}
pub extend GraphError with @debug.Debug::{to_repr}
pub extend GraphError with Show::{to_string, output}
pub extend Graph with @debug.Debug::{to_repr}
