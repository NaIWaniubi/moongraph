fn push_u32(out : Array[Byte], value : UInt) -> Unit {
  for i in 0..<4 { out.push(((value >> (i * 8)) & 0xFFU).reinterpret_as_int().to_byte()) }
}

fn frame(payload : Array[Byte]) -> Bytes {
  let out : Array[Byte] = []
  push_u32(out, payload.length().reinterpret_as_uint())
  for byte in payload { out.push(byte) }
  push_u32(out, @storage.crc32(Bytes::from_array(payload[:])))
  Bytes::from_array(out[:])
}

test "WAL rejects negative string lengths without panicking" {
  let payload : Array[Byte] = [1]
  for _ in 0..<8 { payload.push(0) }
  payload.push(0)
  payload.push(0)
  payload.push(1)
  payload.push(0)
  payload.push(0)
  payload.push(0)
  payload.push(0x80)
  let recovery = @storage.recover_wal(frame(payload))
  assert_eq(recovery.stop, @storage.Invalid)
  assert_eq(recovery.graph.counts(), (0, 0))
}

test "WAL bounds nested value depth" {
  let payload : Array[Byte] = [1]
  for _ in 0..<8 { payload.push(0) }
  payload.push(0)
  payload.push(0)
  payload.push(1)
  payload.push(0)
  payload.push(1)
  payload.push('x'.to_int().to_byte())
  for _ in 0..<300 {
    payload.push(5)
    payload.push(1)
    payload.push(0)
    payload.push(0)
    payload.push(0)
  }
  payload.push(0)
  let recovery = @storage.recover_wal(frame(payload))
  assert_eq(recovery.stop, @storage.Invalid)
  assert_eq(recovery.graph.counts(), (0, 0))
}

test "snapshot roundtrip preserves graph values and topology" {
  let graph = @core.Graph::new()
  let props = @hashmap.HashMap([("name", @core.Str("Alice")), ("age", @core.Int(30L)), ("active", @core.Bool(true)), ("score", @core.Float(1.5)), ("tags", @core.List([@core.Str("a"), @core.Str("b")]))])
  let a = graph.add_node(["User"], props)
  let b = graph.add_node(["User"], @hashmap.HashMap([]))
  let edge = graph.add_edge(a, b, "KNOWS", @hashmap.HashMap([("weight", @core.Float(0.5))]))
  let restored = @storage.decode_snapshot(@storage.encode_snapshot(graph))
  assert_eq(restored.counts(), (2, 1))
  assert_eq(restored.node(a).props.get("name"), Some(@core.Str("Alice")))
  assert_eq(restored.node(a).props.get("score"), Some(@core.Float(1.5)))
  assert_eq(restored.edge(edge).to, b)
  assert_eq(restored.out_edges(a), [edge])
}

test "WAL recovery keeps complete prefix and reports truncated tail" {
  let graph = @core.Graph::new()
  let a = graph.add_node(["User"], @hashmap.HashMap([]))
  let b = graph.add_node(["User"], @hashmap.HashMap([]))
  let edge = graph.add_edge(a, b, "KNOWS", @hashmap.HashMap([]))
  let first = @storage.encode_wal_entry(@storage.AddNode(a, ["User"], @hashmap.HashMap([])))
  let node_b = @storage.encode_wal_entry(@storage.AddNode(b, ["User"], @hashmap.HashMap([])))
  let second = @storage.encode_wal_entry(@storage.AddEdge(edge, a, b, "KNOWS", @hashmap.HashMap([])))
  let joined = first.to_array()
  for byte in node_b.iter() { joined.push(byte) }
  for byte in second.iter() { joined.push(byte) }
  joined.push(0x01)
  let data = Bytes::from_array(joined[:])
  let recovery = @storage.recover_wal(data)
  assert_eq(recovery.stop, @storage.Truncated)
  assert_eq(recovery.valid_bytes, first.length() + node_b.length() + second.length())
  assert_eq(recovery.graph.counts(), (2, 1))
}

test "WAL recovery stops before a checksum mismatch" {
  let graph = @core.Graph::new()
  let id = graph.add_node(["User"], @hashmap.HashMap([]))
  let frame = @storage.encode_wal_entry(@storage.AddNode(id, ["User"], @hashmap.HashMap([]))).to_array()
  frame[frame.length() - 1] = frame[frame.length() - 1] ^ 0xFF
  let recovery = @storage.recover_wal(Bytes::from_array(frame[:]))
  assert_eq(recovery.stop, @storage.Checksum)
  assert_eq(recovery.valid_bytes, 0)
  assert_eq(recovery.graph.counts(), (0, 0))
}
