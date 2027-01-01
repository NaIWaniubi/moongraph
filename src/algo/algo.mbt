fn[T] get_or(map : @hashmap.HashMap[Int64, T], key : Int64, default : T) -> T {
  match map.get(key) { Some(value) => value; None => default }
}

pub(all) suberror AlgorithmError {
  DepthLimit(Int)
  ExpansionLimit(Int)
  InvalidArguments(String)
} derive(Eq, Debug)

pub impl Show for AlgorithmError with fn output(self : AlgorithmError, logger : &Logger) -> Unit {
  match self {
    DepthLimit(limit) => { logger.write_string("DFS depth limit exceeded: "); logger.write_string(limit.to_string()) }
    ExpansionLimit(limit) => { logger.write_string("DFS expansion limit exceeded: "); logger.write_string(limit.to_string()) }
    InvalidArguments(message) => { logger.write_string("algorithm argument error: "); logger.write_string(message) }
  }
}

priv struct DfsFrame {
  node : Int64
  depth : Int
}

pub fn bfs(graph : @core.Graph, start : Int64) -> Array[Int64] {
  if !graph.nodes.contains(start) { return [] }
  let visited : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
  let queue : Array[Int64] = [start]
  let order : Array[Int64] = []
  visited.set(start, true)
  let mut head = 0
  while head < queue.length() {
    let current = queue[head]
    head += 1
    order.push(current)
    for edge_id in graph.out_edges(current) {
      let edge = graph.edge(edge_id) catch { _ => continue }
      if !visited.contains(edge.to) {
        visited.set(edge.to, true)
        queue.push(edge.to)
      }
    }
  }
  order
}

pub fn dfs(graph : @core.Graph, start : Int64) -> Array[Int64] raise AlgorithmError {
  dfs_with_limits(graph, start, 1_024, 100_000)
}

pub fn dfs_with_limits(
  graph : @core.Graph,
  start : Int64,
  max_depth : Int,
  max_expansions : Int,
) -> Array[Int64] raise AlgorithmError {
  if !graph.nodes.contains(start) { return [] }
  if max_expansions < 1 { raise AlgorithmError::ExpansionLimit(max_expansions) }
  let visited : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
  let order : Array[Int64] = []
  let stack : Array[DfsFrame] = [DfsFrame::{ node: start, depth: 0 }]
  let mut expansions = 1
  while stack.length() > 0 {
    let frame = stack[stack.length() - 1]
    let _ = stack.pop()
    if visited.contains(frame.node) { continue }
    visited.set(frame.node, true)
    order.push(frame.node)
    let edges = graph.out_edges(frame.node)
    for offset in 0..<edges.length() {
      let edge_id = edges[edges.length() - 1 - offset]
      let edge = graph.edge(edge_id) catch { _ => continue }
      if visited.contains(edge.to) { continue }
      if frame.depth + 1 > max_depth { raise AlgorithmError::DepthLimit(max_depth) }
      if expansions >= max_expansions { raise AlgorithmError::ExpansionLimit(max_expansions) }
      expansions += 1
      stack.push(DfsFrame::{ node: edge.to, depth: frame.depth + 1 })
    }
  }
  order
}

pub fn shortest_path(graph : @core.Graph, start : Int64, goal : Int64) -> Array[Int64]? {
  if !graph.nodes.contains(start) || !graph.nodes.contains(goal) { return None }
  if start == goal { return Some([start]) }
  let previous : @hashmap.HashMap[Int64, Int64] = @hashmap.HashMap([])
  let visited : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
  let queue : Array[Int64] = [start]
  visited.set(start, true)
  let mut head = 0
  while head < queue.length() {
    let current = queue[head]
    head += 1
    for edge_id in graph.out_edges(current) {
      let edge = graph.edge(edge_id) catch { _ => continue }
      if visited.contains(edge.to) { continue }
      visited.set(edge.to, true)
      previous.set(edge.to, current)
      if edge.to == goal {
        let path : Array[Int64] = [goal]
        let mut cursor = goal
        while cursor != start {
          cursor = match previous.get(cursor) { Some(value) => value; None => return None }
          path.push(cursor)
        }
        return Some(path.rev())
      }
      queue.push(edge.to)
    }
  }
  None
}

pub fn connected_components(graph : @core.Graph) -> Array[Array[Int64]] {
  let visited : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
  let components : Array[Array[Int64]] = []
  for entry in graph.nodes {
    let start = entry.0
    if visited.contains(start) { continue }
    let component : Array[Int64] = []
    let queue : Array[Int64] = [start]
    visited.set(start, true)
    let mut head = 0
    while head < queue.length() {
      let current = queue[head]
      head += 1
      component.push(current)
      for edge_id in graph.out_edges(current) {
        let edge = graph.edge(edge_id) catch { _ => continue }
        if !visited.contains(edge.to) { visited.set(edge.to, true); queue.push(edge.to) }
      }
      for edge_id in graph.in_edges(current) {
        let edge = graph.edge(edge_id) catch { _ => continue }
        if !visited.contains(edge.from) { visited.set(edge.from, true); queue.push(edge.from) }
      }
    }
    component.sort_by(fn(a, b) { if a < b { -1 } else if a > b { 1 } else { 0 } })
    components.push(component)
  }
  components.sort_by(fn(a, b) {
    let left = if a.length() > 0 { a[0] } else { 0L }
    let right = if b.length() > 0 { b[0] } else { 0L }
    if left < right { -1 } else if left > right { 1 } else { 0 }
  })
  components
}

pub extend AlgorithmError with Eq::{equal, not_equal}
pub extend AlgorithmError with @debug.Debug::{to_repr}
pub extend AlgorithmError with Show::{to_string, output}

pub fn pagerank(
  graph : @core.Graph,
  damping : Double,
  iterations : Int,
) -> @hashmap.HashMap[Int64, Double] {
  let count = graph.nodes.length()
  let ranks : @hashmap.HashMap[Int64, Double] = @hashmap.HashMap([])
  if count == 0 { return ranks }
  let initial = 1.0 / count.to_double()
  for entry in graph.nodes { ranks.set(entry.0, initial) }
  let rounds = iterations.max(0)
  for _ in 0..<rounds {
    let mut dangling = 0.0
    for entry in graph.nodes {
      if graph.out_edges(entry.0).length() == 0 { dangling += get_or(ranks, entry.0, 0.0) }
    }
    let base = (1.0 - damping) / count.to_double() + damping * dangling / count.to_double()
    let next : @hashmap.HashMap[Int64, Double] = @hashmap.HashMap([])
    for entry in graph.nodes { next.set(entry.0, base) }
    for entry in graph.nodes {
      let from = entry.0
      let out_degree = graph.out_edges(from).length()
      if out_degree == 0 { continue }
      let share = damping * get_or(ranks, from, 0.0) / out_degree.to_double()
      for edge_id in graph.out_edges(from) {
        let edge = graph.edge(edge_id) catch { _ => continue }
        let current = get_or(next, edge.to, 0.0)
        next.set(edge.to, current + share)
      }
    }
    for entry in graph.nodes { ranks.set(entry.0, get_or(next, entry.0, 0.0)) }
  }
  ranks
}
