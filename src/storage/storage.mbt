pub(all) suberror StorageError {
  Truncated
  Invalid
  Version
} derive(Eq, Debug)

pub impl Show for StorageError with fn output(self : StorageError, logger : &Logger) -> Unit {
  match self {
    Truncated => logger.write_string("truncated graph storage")
    Invalid => logger.write_string("invalid graph storage")
    Version => logger.write_string("unsupported graph storage version")
  }
}

pub(all) enum WalEntry {
  AddNode(Int64, Array[String], @hashmap.HashMap[String, @core.Value])
  AddEdge(Int64, Int64, Int64, String, @hashmap.HashMap[String, @core.Value])
  SetNodeProp(Int64, String, @core.Value)
  SetEdgeProp(Int64, String, @core.Value)
  DeleteNode(Int64)
  DeleteEdge(Int64)
} derive(Debug)

pub(all) enum WalStop {
  Complete
  Truncated
  Checksum
  Invalid
} derive(Eq, Debug)

pub(all) struct WalRecovery {
  graph : @core.Graph
  valid_bytes : Int
  stop : WalStop
} derive(Debug)

fn push_u16(out : Array[Byte], value : Int) -> Unit {
  out.push((value & 0xFF).to_byte())
  out.push(((value >> 8) & 0xFF).to_byte())
}

fn push_u32(out : Array[Byte], value : Int) -> Unit {
  out.push((value & 0xFF).to_byte())
  out.push(((value >> 8) & 0xFF).to_byte())
  out.push(((value >> 16) & 0xFF).to_byte())
  out.push(((value >> 24) & 0xFF).to_byte())
}

fn push_u64(out : Array[Byte], value : UInt64) -> Unit {
  for i in 0..<8 { out.push(((value >> (i * 8)) & 0xFFUL).reinterpret_as_int64().to_int().to_byte()) }
}

fn write_string(out : Array[Byte], value : String) -> Unit {
  let bytes = @utf8.encode(value)
  push_u32(out, bytes.length())
  for byte in bytes.iter() { out.push(byte) }
}

fn write_value(out : Array[Byte], value : @core.Value) -> Unit {
  match value {
    @core.Null => out.push(0)
    @core.Int(number) => { out.push(1); push_u64(out, number.reinterpret_as_uint64()) }
    @core.Float(number) => { out.push(2); push_u64(out, number.reinterpret_as_uint64()) }
    @core.Bool(bool) => { out.push(3); out.push(if bool { 1 } else { 0 }) }
    @core.Str(text) => { out.push(4); write_string(out, text) }
    @core.List(values) => {
      out.push(5)
      push_u32(out, values.length())
      for item in values { write_value(out, item) }
    }
  }
}

fn write_props(out : Array[Byte], props : @hashmap.HashMap[String, @core.Value]) -> Unit {
  push_u16(out, props.length())
  for entry in props {
    write_string(out, entry.0)
    write_value(out, entry.1)
  }
}

pub(all) struct Reader {
  data : Bytes
  mut pos : Int
}

fn Reader::take(self : Reader, count : Int) -> Bytes raise StorageError {
  if count < 0 { raise StorageError::Invalid }
  if count > self.data.length() - self.pos { raise StorageError::Truncated }
  let value = self.data.get_view(start=self.pos, end=self.pos + count).unwrap().to_owned()
  self.pos += count
  value
}

fn Reader::byte(self : Reader) -> Byte raise StorageError {
  if self.pos >= self.data.length() { raise StorageError::Truncated }
  let value = self.data[self.pos]
  self.pos += 1
  value
}

fn Reader::u16(self : Reader) -> Int raise StorageError {
  let bytes = self.take(2)
  bytes[0].to_int() | (bytes[1].to_int() << 8)
}

fn Reader::u32(self : Reader) -> Int raise StorageError {
  let bytes = self.take(4)
  bytes[0].to_int() | (bytes[1].to_int() << 8) | (bytes[2].to_int() << 16) | (bytes[3].to_int() << 24)
}

fn Reader::u64(self : Reader) -> UInt64 raise StorageError {
  let bytes = self.take(8)
  let mut value = 0UL
  for i in 0..<8 { value = value | (bytes[i].to_int().to_int64().reinterpret_as_uint64() << (i * 8)) }
  value
}

fn Reader::string(self : Reader) -> String raise StorageError {
  let length = self.u32()
  let bytes = self.take(length)
  @utf8.decode(bytes) catch { _ => raise StorageError::Invalid }
}

fn Reader::value(self : Reader) -> @core.Value raise StorageError {
  self.value_at_depth(0)
}

fn Reader::value_at_depth(self : Reader, depth : Int) -> @core.Value raise StorageError {
  if depth > 256 { raise StorageError::Invalid }
  let tag = self.byte().to_int()
  match tag {
    0 => @core.Null
    1 => @core.Int(self.u64().reinterpret_as_int64())
    2 => @core.Float(self.u64().reinterpret_as_double())
    3 => if self.byte() == 0 { @core.Bool(false) } else { @core.Bool(true) }
    4 => @core.Str(self.string())
    5 => {
      let count = self.u32()
      if count < 0 || count > 1_000_000 { raise StorageError::Invalid }
      let values : Array[@core.Value] = []
      for _ in 0..<count { values.push(self.value_at_depth(depth + 1)) }
      @core.List(values)
    }
    _ => raise StorageError::Invalid
  }
}

fn Reader::props(self : Reader) -> @hashmap.HashMap[String, @core.Value] raise StorageError {
  let count = self.u16()
  if count > 10_000 { raise StorageError::Invalid }
  let props : @hashmap.HashMap[String, @core.Value] = @hashmap.HashMap([])
  for _ in 0..<count {
    let key = self.string()
    props.set(key, self.value())
  }
  props
}

fn Reader::labels(self : Reader) -> Array[String] raise StorageError {
  let count = self.u16()
  if count > 1000 { raise StorageError::Invalid }
  let labels : Array[String] = []
  for _ in 0..<count { labels.push(self.string()) }
  labels
}

fn crc_table() -> Array[UInt] {
  let table : Array[UInt] = []
  for n in 0..<256 {
    let mut value = n.reinterpret_as_uint()
    for _ in 0..<8 { value = if (value & 1U) != 0U { (value >> 1) ^ 0xEDB8_8320U } else { value >> 1 } }
    table.push(value)
  }
  table
}

let crc_values : Array[UInt] = crc_table()

pub fn crc32(data : Bytes) -> UInt {
  let mut value = 0xFFFF_FFFFU
  for byte in data.iter() {
    let index = ((value ^ byte.to_int().reinterpret_as_uint()) & 0xFFU).reinterpret_as_int()
    value = (value >> 8) ^ crc_values[index]
  }
  value ^ 0xFFFF_FFFFU
}

pub fn encode_snapshot(graph : @core.Graph) -> Bytes {
  let out : Array[Byte] = []
  for byte in "MGRAPH01".to_array() { out.push(byte.to_int().to_byte()) }
  push_u32(out, graph.nodes.length())
  push_u32(out, graph.edges.length())
  for entry in graph.nodes {
    let node = entry.1
    push_u64(out, node.id.reinterpret_as_uint64())
    push_u16(out, node.labels.length())
    for label in node.labels { write_string(out, label) }
    write_props(out, node.props)
  }
  for id in graph.edge_order {
    let edge = graph.edge(id) catch { _ => continue }
    push_u64(out, edge.id.reinterpret_as_uint64())
    push_u64(out, edge.from.reinterpret_as_uint64())
    push_u64(out, edge.to.reinterpret_as_uint64())
    write_string(out, edge.kind)
    write_props(out, edge.props)
  }
  Bytes::from_array(out[:])
}

pub fn decode_snapshot(data : Bytes) -> @core.Graph raise StorageError {
  let reader = Reader::{ data, pos: 0 }
  let magic = reader.take(8)
  let expected = "MGRAPH01".to_array()
  for i in 0..<8 { if magic[i].to_int() != expected[i].to_int() { raise StorageError::Version } }
  let node_count = reader.u32()
  let edge_count = reader.u32()
  if node_count < 0 || edge_count < 0 || node_count > 10_000_000 || edge_count > 50_000_000 { raise StorageError::Invalid }
  let graph = @core.Graph::new()
  for _ in 0..<node_count {
    let id = reader.u64().reinterpret_as_int64()
    let labels = reader.labels()
    let props = reader.props()
    graph.add_node_with_id(id, labels, props)
  }
  for _ in 0..<edge_count {
    let id = reader.u64().reinterpret_as_int64()
    let from = reader.u64().reinterpret_as_int64()
    let to = reader.u64().reinterpret_as_int64()
    let kind = reader.string()
    let props = reader.props()
    graph.add_edge_with_id(id, from, to, kind, props) catch { _ => raise StorageError::Invalid }
  }
  if reader.pos != data.length() { raise StorageError::Invalid }
  graph
}

fn write_entry(out : Array[Byte], entry : WalEntry) -> Unit {
  match entry {
    AddNode(id, labels, props) => {
      out.push(1)
      push_u64(out, id.reinterpret_as_uint64())
      push_u16(out, labels.length())
      for label in labels { write_string(out, label) }
      write_props(out, props)
    }
    AddEdge(id, from, to, kind, props) => {
      out.push(2)
      push_u64(out, id.reinterpret_as_uint64())
      push_u64(out, from.reinterpret_as_uint64())
      push_u64(out, to.reinterpret_as_uint64())
      write_string(out, kind)
      write_props(out, props)
    }
    SetNodeProp(id, key, value) => {
      out.push(3)
      push_u64(out, id.reinterpret_as_uint64())
      write_string(out, key)
      write_value(out, value)
    }
    SetEdgeProp(id, key, value) => {
      out.push(4)
      push_u64(out, id.reinterpret_as_uint64())
      write_string(out, key)
      write_value(out, value)
    }
    DeleteNode(id) => {
      out.push(5)
      push_u64(out, id.reinterpret_as_uint64())
    }
    DeleteEdge(id) => {
      out.push(6)
      push_u64(out, id.reinterpret_as_uint64())
    }
  }
}

fn read_entry(reader : Reader) -> WalEntry raise StorageError {
  let tag = reader.byte().to_int()
  match tag {
    1 => {
      let id = reader.u64().reinterpret_as_int64()
      let labels = reader.labels()
      let props = reader.props()
      AddNode(id, labels, props)
    }
    2 => {
      let id = reader.u64().reinterpret_as_int64()
      let from = reader.u64().reinterpret_as_int64()
      let to = reader.u64().reinterpret_as_int64()
      let kind = reader.string()
      let props = reader.props()
      AddEdge(id, from, to, kind, props)
    }
    3 => {
      let id = reader.u64().reinterpret_as_int64()
      let key = reader.string()
      let value = reader.value()
      SetNodeProp(id, key, value)
    }
    4 => {
      let id = reader.u64().reinterpret_as_int64()
      let key = reader.string()
      let value = reader.value()
      SetEdgeProp(id, key, value)
    }
    5 => DeleteNode(reader.u64().reinterpret_as_int64())
    6 => DeleteEdge(reader.u64().reinterpret_as_int64())
    _ => raise StorageError::Invalid
  }
}

pub fn encode_wal_entry(entry : WalEntry) -> Bytes {
  let payload : Array[Byte] = []
  write_entry(payload, entry)
  let out : Array[Byte] = []
  push_u32(out, payload.length())
  for byte in payload.iter() { out.push(byte) }
  let crc = crc32(Bytes::from_array(payload[:]))
  push_u32(out, crc.reinterpret_as_int())
  Bytes::from_array(out[:])
}

fn apply_entry(graph : @core.Graph, entry : WalEntry) -> Unit raise StorageError {
  match entry {
    AddNode(id, labels, props) => graph.add_node_with_id(id, labels, props)
    AddEdge(id, from, to, kind, props) => graph.add_edge_with_id(id, from, to, kind, props) catch { _ => raise StorageError::Invalid }
    SetNodeProp(id, key, value) => graph.set_node_prop(id, key, value) catch { _ => raise StorageError::Invalid }
    SetEdgeProp(id, key, value) => graph.set_edge_prop(id, key, value) catch { _ => raise StorageError::Invalid }
    DeleteNode(id) => graph.remove_node(id) catch { _ => raise StorageError::Invalid }
    DeleteEdge(id) => graph.remove_edge(id) catch { _ => raise StorageError::Invalid }
  }
}

/// Apply one WAL entry to an existing graph (used by tests and replays).
pub fn apply_wal_entry(graph : @core.Graph, entry : WalEntry) -> Unit raise StorageError {
  apply_entry(graph, entry)
}

/// Encode the whole graph as a compact WAL (AddNode entries in id order,
/// then AddEdge entries in edge order) so a fresh recovery reproduces it.
pub fn encode_graph_wal(graph : @core.Graph) -> Bytes {
  let out : Array[Byte] = []
  let node_ids : Array[Int64] = []
  for entry in graph.nodes { node_ids.push(entry.0) }
  node_ids.sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
  for id in node_ids {
    let node = graph.node(id) catch { _ => continue }
    let frame = encode_wal_entry(AddNode(node.id, node.labels, node.props))
    for byte in frame.iter() { out.push(byte) }
  }
  for id in graph.edge_order {
    let edge = graph.edge(id) catch { _ => continue }
    let frame = encode_wal_entry(AddEdge(edge.id, edge.from, edge.to, edge.kind, edge.props))
    for byte in frame.iter() { out.push(byte) }
  }
  Bytes::from_array(out[:])
}

pub fn recover_wal(data : Bytes) -> WalRecovery {
  let graph = @core.Graph::new()
  let mut offset = 0
  while offset < data.length() {
    if offset + 4 > data.length() { return WalRecovery::{ graph, valid_bytes: offset, stop: Truncated } }
    let length = data[offset].to_int() | (data[offset + 1].to_int() << 8) | (data[offset + 2].to_int() << 16) | (data[offset + 3].to_int() << 24)
    if length < 0 || length > 64 * 1024 * 1024 { return WalRecovery::{ graph, valid_bytes: offset, stop: Invalid } }
    if length > data.length() - offset - 8 { return WalRecovery::{ graph, valid_bytes: offset, stop: Truncated } }
    let frame_end = offset + 4 + length + 4
    let payload = data.get_view(start=offset + 4, end=offset + 4 + length).unwrap().to_owned()
    let stored_crc = (data[offset + 4 + length].to_int() | (data[offset + 5 + length].to_int() << 8) | (data[offset + 6 + length].to_int() << 16) | (data[offset + 7 + length].to_int() << 24)).reinterpret_as_uint()
    if crc32(payload) != stored_crc { return WalRecovery::{ graph, valid_bytes: offset, stop: Checksum } }
    let reader = Reader::{ data: payload, pos: 0 }
    let entry = read_entry(reader) catch { _ => return WalRecovery::{ graph, valid_bytes: offset, stop: Invalid } }
    if reader.pos != payload.length() { return WalRecovery::{ graph, valid_bytes: offset, stop: Invalid } }
    apply_entry(graph, entry) catch { _ => return WalRecovery::{ graph, valid_bytes: offset, stop: Invalid } }
    offset = frame_end
  }
  WalRecovery::{ graph, valid_bytes: offset, stop: Complete }
}

pub extend StorageError with Eq::{equal, not_equal}
pub extend StorageError with @debug.Debug::{to_repr}
pub extend StorageError with Show::{to_string, output}
pub extend WalEntry with @debug.Debug::{to_repr}
pub extend WalStop with Eq::{equal, not_equal}
pub extend WalStop with @debug.Debug::{to_repr}
pub extend WalRecovery with @debug.Debug::{to_repr}
