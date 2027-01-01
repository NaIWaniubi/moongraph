fn[T] storage_fail(message : String) -> T {
  println(message)
  abort(message)
}

fn concat_entries(entries : Array[@storage.WalEntry]) -> Bytes {
  let out : Array[Byte] = []
  for entry in entries {
    let frame = @storage.encode_wal_entry(entry)
    for byte in frame.iter() { out.push(byte) }
  }
  Bytes::from_array(out[:])
}

test "WAL replays add, set and delete entries in order" {
  let entries : Array[@storage.WalEntry] = [
    @storage.AddNode(1L, ["Person"], @hashmap.HashMap([("name", @core.Str("Alice")), ("age", @core.Int(30L))])),
    @storage.AddNode(2L, ["Person"], @hashmap.HashMap([("name", @core.Str("Bob"))])),
    @storage.AddEdge(1L, 1L, 2L, "KNOWS", @hashmap.HashMap([("since", @core.Int(2020L))])),
    @storage.SetNodeProp(1L, "age", @core.Int(31L)),
    @storage.SetEdgeProp(1L, "since", @core.Int(2021L)),
  ]
  let wire = concat_entries(entries)
  let recovery = @storage.recover_wal(wire)
  assert_eq(recovery.stop, @storage.Complete)
  assert_eq(recovery.valid_bytes, wire.length())
  let node = recovery.graph.node(1L) catch { error => storage_fail(error.to_string()) }
  assert_eq(node.props.get("age"), Some(@core.Int(31L)))
  let edge = recovery.graph.edge(1L) catch { error => storage_fail(error.to_string()) }
  assert_eq(edge.props.get("since"), Some(@core.Int(2021L)))
}

test "WAL replays delete edge and delete node entries" {
  let edge_entries : Array[@storage.WalEntry] = [
    @storage.AddNode(1L, ["P"], @hashmap.HashMap([])),
    @storage.AddNode(2L, ["P"], @hashmap.HashMap([])),
    @storage.AddEdge(1L, 1L, 2L, "E", @hashmap.HashMap([])),
    @storage.DeleteEdge(1L),
  ]
  let recovery = @storage.recover_wal(concat_entries(edge_entries))
  assert_eq(recovery.stop, @storage.Complete)
  assert_eq(recovery.graph.counts(), (2, 0))
  let node_entries : Array[@storage.WalEntry] = [
    @storage.AddNode(1L, ["P"], @hashmap.HashMap([])),
    @storage.AddNode(2L, ["P"], @hashmap.HashMap([])),
    @storage.AddEdge(1L, 1L, 2L, "E", @hashmap.HashMap([])),
    @storage.DeleteNode(1L),
  ]
  let second = @storage.recover_wal(concat_entries(node_entries))
  assert_eq(second.stop, @storage.Complete)
  assert_eq(second.graph.counts(), (1, 0))
}

test "WAL checksum stops at a corrupted set entry" {
  let wire = concat_entries([
    @storage.AddNode(1L, ["P"], @hashmap.HashMap([])),
    @storage.SetNodeProp(1L, "name", @core.Str("Alice")),
  ])
  let arr = wire.to_array()
  arr[arr.length() - 3] = (arr[arr.length() - 3].to_int() ^ 0xFF).to_byte()
  let recovery = @storage.recover_wal(Bytes::from_array(arr[:]))
  assert_eq(recovery.stop, @storage.Checksum)
  assert_eq(recovery.graph.counts(), (1, 0))
}

test "graph WAL encoding roundtrips through recovery" {
  let graph = @core.Graph::new()
  let alice = graph.add_node(["Person"], @hashmap.HashMap([("name", @core.Str("Alice"))]))
  let bob = graph.add_node(["Person"], @hashmap.HashMap([("name", @core.Str("Bob"))]))
  let _ = graph.add_edge(alice, bob, "KNOWS", @hashmap.HashMap([("since", @core.Int(2020L))])) catch { _ => 0L }
  let recovery = @storage.recover_wal(@storage.encode_graph_wal(graph))
  assert_eq(recovery.stop, @storage.Complete)
  assert_eq(recovery.graph.counts(), (2, 1))
  let edge = recovery.graph.edge(1L) catch { error => storage_fail(error.to_string()) }
  assert_eq(edge.kind, "KNOWS")
  assert_eq(edge.props.get("since"), Some(@core.Int(2020L)))
}

test "apply_wal_entry mutates an existing graph" {
  let graph = @core.Graph::new()
  let _ = graph.add_node(["P"], @hashmap.HashMap([("name", @core.Str("Alice"))]))
  @storage.apply_wal_entry(graph, @storage.SetNodeProp(1L, "age", @core.Int(30L))) catch { error => storage_fail(error.to_string()) }
  let node = graph.node(1L) catch { error => storage_fail(error.to_string()) }
  assert_eq(node.props.get("age"), Some(@core.Int(30L)))
}
