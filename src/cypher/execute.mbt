pub(all) enum Entity {
  Node(Int64)
  Edge(Int64)
} derive(Eq, Debug)

fn empty_binding() -> @hashmap.HashMap[String, Entity] {
  @hashmap.HashMap([])
}

fn clone_binding(binding : @hashmap.HashMap[String, Entity]) -> @hashmap.HashMap[String, Entity] {
  binding.copy()
}

priv struct MatchBudget {
  options : ExecuteOptions
  mut expanded_nodes : Int
  mut intermediate_results : Int
  mut scanned_relationships : Int
  relationships : @hashmap.HashMap[Int64, Bool]
}

fn MatchBudget::new(options : ExecuteOptions) -> MatchBudget {
  { options: options, expanded_nodes: 0, intermediate_results: 0, scanned_relationships: 0, relationships: @hashmap.HashMap([]) }
}

fn MatchBudget::expand_node(self : MatchBudget) -> Unit raise QueryError {
  if self.expanded_nodes >= self.options.max_expansions {
    raise QueryError::Budget("expanded nodes")
  }
  self.expanded_nodes += 1
}

fn MatchBudget::record_result(self : MatchBudget) -> Unit raise QueryError {
  if self.intermediate_results >= self.options.max_results {
    raise QueryError::Budget("intermediate results")
  }
  self.intermediate_results += 1
}

fn MatchBudget::track_relationship(self : MatchBudget, edge_id : Int64) -> Unit raise QueryError {
  if self.scanned_relationships >= self.options.max_relationships {
    raise QueryError::Budget("relationships")
  }
  self.scanned_relationships += 1
  if self.relationships.contains(edge_id) { return }
  if self.relationships.length() >= self.options.max_relationships {
    raise QueryError::Budget("relationships")
  }
  self.relationships.set(edge_id, true)
}

priv struct PathFrame {
  current : Int64
  binding : @hashmap.HashMap[String, Entity]
  depth : Int
  relations : @hashmap.HashMap[Int64, Bool]
}

fn value_of(entity : Entity) -> @core.Value {
  match entity {
    Node(id) => @core.Int(id)
    Edge(id) => @core.Int(id)
  }
}

fn node_prop(graph : @core.Graph, id : Int64, prop : String) -> @core.Value {
  let node = graph.node(id) catch { _ => return @core.Null }
  match node.props.get(prop) { Some(value) => value; None => @core.Null }
}

fn edge_prop(graph : @core.Graph, id : Int64, prop : String) -> @core.Value {
  let edge = graph.edge(id) catch { _ => return @core.Null }
  match edge.props.get(prop) { Some(value) => value; None => @core.Null }
}

fn node_labels(graph : @core.Graph, id : Int64) -> Array[@core.Value] {
  let node = graph.node(id) catch { _ => return [] }
  node.labels.map(fn(label) { @core.Str(label) })
}

fn edge_kind(graph : @core.Graph, id : Int64) -> @core.Value {
  let edge = graph.edge(id) catch { _ => return @core.Null }
  @core.Str(edge.kind)
}

fn truth(value : @core.Value) -> Bool raise QueryError {
  match value {
    @core.Bool(value) => value
    @core.Int(value) => value != 0L
    @core.Float(value) => value != 0.0
    @core.Null => false
    _ => raise QueryError::Type("expected boolean")
  }
}

fn eval_expr(
  graph : @core.Graph,
  binding : @hashmap.HashMap[String, Entity],
  expr : Expr,
) -> @core.Value raise QueryError {
  match expr {
    Literal(value) => value
    Var(name) => match binding.get(name) {
      Some(entity) => value_of(entity)
      None => raise QueryError::Name(name)
    }
    Prop(inner, prop) => {
      match inner {
        Var(name) => match binding.get(name) {
          Some(Node(id)) => node_prop(graph, id, prop)
          Some(Edge(id)) => edge_prop(graph, id, prop)
          None => raise QueryError::Name(name)
        }
        _ => raise QueryError::Type("property base must be a variable")
      }
    }
    Eq(left, right) => @core.Bool(@core.compare_values(eval_expr(graph, binding, left), eval_expr(graph, binding, right)) == 0)
    Ne(left, right) => @core.Bool(@core.compare_values(eval_expr(graph, binding, left), eval_expr(graph, binding, right)) != 0)
    Lt(left, right) => @core.Bool(@core.compare_values(eval_expr(graph, binding, left), eval_expr(graph, binding, right)) < 0)
    Le(left, right) => @core.Bool(@core.compare_values(eval_expr(graph, binding, left), eval_expr(graph, binding, right)) <= 0)
    Gt(left, right) => @core.Bool(@core.compare_values(eval_expr(graph, binding, left), eval_expr(graph, binding, right)) > 0)
    Ge(left, right) => @core.Bool(@core.compare_values(eval_expr(graph, binding, left), eval_expr(graph, binding, right)) >= 0)
    And(left, right) => @core.Bool(truth(eval_expr(graph, binding, left)) && truth(eval_expr(graph, binding, right)))
    Or(left, right) => @core.Bool(truth(eval_expr(graph, binding, left)) || truth(eval_expr(graph, binding, right)))
    Not(inner) => @core.Bool(!truth(eval_expr(graph, binding, inner)))
    Add(left, right) => {
      let a = eval_expr(graph, binding, left).as_float() catch { _ => raise QueryError::Type("expected number") }
      let b = eval_expr(graph, binding, right).as_float() catch { _ => raise QueryError::Type("expected number") }
      @core.Float(a + b)
    }
    Sub(left, right) => {
      let a = eval_expr(graph, binding, left).as_float() catch { _ => raise QueryError::Type("expected number") }
      let b = eval_expr(graph, binding, right).as_float() catch { _ => raise QueryError::Type("expected number") }
      @core.Float(a - b)
    }
    Mul(left, right) => {
      let a = eval_expr(graph, binding, left).as_float() catch { _ => raise QueryError::Type("expected number") }
      let b = eval_expr(graph, binding, right).as_float() catch { _ => raise QueryError::Type("expected number") }
      @core.Float(a * b)
    }
    Div(left, right) => {
      let a = eval_expr(graph, binding, left).as_float() catch { _ => raise QueryError::Type("expected number") }
      let divisor = eval_expr(graph, binding, right).as_float() catch { _ => raise QueryError::Type("expected number") }
      if divisor == 0 { raise QueryError::Type("division by zero") }
      @core.Float(a / divisor)
    }
    Function(name, args) => eval_function(graph, binding, name, args)
  }
}

fn eval_function(
  graph : @core.Graph,
  binding : @hashmap.HashMap[String, Entity],
  name : String,
  args : Array[Expr],
) -> @core.Value raise QueryError {
  let unary = name == "ID" || name == "TYPE" || name == "LABELS" || name == "TOLOWER" || name == "TOUPPER" || name == "TOSTRING" || name == "SIZE"
  if unary && args.length() != 1 { raise QueryError::Type(name + " expects one argument") }
  match name {
    "ID" => match args[0] { Var(name) => match binding.get(name) { Some(entity) => value_of(entity); None => raise QueryError::Name(name) }; _ => raise QueryError::Type("id expects variable") }
    "TYPE" => match args[0] {
      Var(name) => match binding.get(name) {
        Some(Edge(id)) => edge_kind(graph, id)
        Some(Node(_)) => @core.Str("Node")
        None => raise QueryError::Name(name)
      }
      _ => raise QueryError::Type("type expects variable")
    }
    "LABELS" => match args[0] {
      Var(name) => match binding.get(name) {
        Some(Node(id)) => @core.List(node_labels(graph, id))
        _ => raise QueryError::Type("labels expects node")
      }
      _ => raise QueryError::Type("labels expects node")
    }
    "TOLOWER" | "TOUPPER" => {
      let value = eval_expr(graph, binding, args[0]).as_str() catch { _ => raise QueryError::Type("expected string") }
      @core.Str(if name == "TOLOWER" { value.to_lower() } else { value.to_upper() })
    }
    "TOSTRING" => @core.Str(eval_expr(graph, binding, args[0]).display())
    "SIZE" => match eval_expr(graph, binding, args[0]) { @core.List(values) => @core.Int(values.length().to_int64()); @core.Str(value) => @core.Int(value.to_array().length().to_int64()); _ => raise QueryError::Type("size expects list or string") }
    _ => raise QueryError::Name(name)
  }
}

fn node_matches(graph : @core.Graph, id : Int64, pattern : NodePattern) -> Bool {
  let node = graph.node(id) catch { _ => return false }
  for label in pattern.labels { if !node.labels.contains(label) { return false } }
  for entry in pattern.props {
    if node.props.get(entry.0) != Some(entry.1) { return false }
  }
  true
}

fn node_candidates(
  graph : @core.Graph,
  binding : @hashmap.HashMap[String, Entity],
  pattern : NodePattern,
  budget : MatchBudget,
  limit : Int?,
) -> Array[Int64] raise QueryError {
  match binding.get(pattern.variable) {
    Some(Node(id)) => {
      budget.expand_node()
      if node_matches(graph, id, pattern) { [id] } else { [] }
    }
    Some(_) => []
    None => {
      let candidates = if pattern.labels.length() > 0 {
        let label = pattern.labels[0]
        let mut indexed = graph.nodes_with_label(label)
        for entry in pattern.props {
          indexed = graph.nodes_with_property(label, entry.0, entry.1)
          break
        }
        indexed
      } else {
        graph.nodes.keys().to_array()
      }
      let matched : Array[Int64] = []
      for id in candidates {
        budget.expand_node()
        if node_matches(graph, id, pattern) { matched.push(id) }
        match limit {
          Some(value) if matched.length() >= value => break
          _ => ()
        }
      }
      matched
    }
  }
}

fn edge_matches(graph : @core.Graph, id : Int64, from : Int64, pattern : EdgePattern) -> Bool {
  let edge = graph.edge(id) catch { _ => return false }
  if edge.from != from { return false }
  match pattern.kind {
    Some(kind) => if edge.kind != kind { return false }
    None => ()
  }
  for entry in pattern.props {
    if edge.props.get(entry.0) != Some(entry.1) { return false }
  }
  true
}

fn walk_paths(
  graph : @core.Graph,
  current : Int64,
  pattern : EdgePattern,
  target_var : String,
  binding : @hashmap.HashMap[String, Entity],
  depth : Int,
  relations : @hashmap.HashMap[Int64, Bool],
  output : Array[@hashmap.HashMap[String, Entity]],
  budget : MatchBudget,
  limit : Int?,
) -> Unit raise QueryError {
  if pattern.max > budget.options.max_depth {
    raise QueryError::DepthLimit(budget.options.max_depth)
  }
  budget.expand_node()
  let stack : Array[PathFrame] = [PathFrame::{
    current: current,
    binding: binding,
    depth: depth,
    relations: relations,
  }]
  while stack.length() > 0 {
    let frame = stack[stack.length() - 1]
    let _ = stack.pop()
    if frame.depth >= pattern.min {
      budget.record_result()
      output.push(frame.binding)
      match limit {
        Some(value) if output.length() >= value => return
        _ => ()
      }
    }
    if frame.depth >= pattern.max { continue }
    let edges = graph.out_edges(frame.current)
    for offset in 0..<edges.length() {
      let edge_id = edges[edges.length() - 1 - offset]
      budget.track_relationship(edge_id)
      if frame.relations.contains(edge_id) { continue }
      if !edge_matches(graph, edge_id, frame.current, pattern) { continue }
      let edge = graph.edge(edge_id) catch { _ => continue }
      let next = clone_binding(frame.binding)
      match pattern.variable { Some(name) => next.set(name, Entity::Edge(edge_id)); None => () }
      next.set(target_var, Entity::Node(edge.to))
      let next_relations = frame.relations.copy()
      next_relations.set(edge_id, true)
      budget.expand_node()
      stack.push(PathFrame::{
        current: edge.to,
        binding: next,
        depth: frame.depth + 1,
        relations: next_relations,
      })
    }
  }
}

fn match_pattern(
  graph : @core.Graph,
  pattern : Pattern,
  initial : Array[@hashmap.HashMap[String, Entity]],
  budget : MatchBudget,
  limit : Int?,
) -> Array[@hashmap.HashMap[String, Entity]] raise QueryError {
  let mut bindings = initial
  for node_index in 0..<pattern.nodes.length() {
    let node_pattern = pattern.nodes[node_index]
    let next : Array[@hashmap.HashMap[String, Entity]] = []
    for binding in bindings {
      for id in node_candidates(graph, binding, node_pattern, budget, limit) {
        let extended = clone_binding(binding)
        extended.set(node_pattern.variable, Entity::Node(id))
        budget.record_result()
        next.push(extended)
        match limit {
          Some(value) if next.length() >= value => break
          _ => ()
        }
      }
      match limit {
        Some(value) if next.length() >= value => break
        _ => ()
      }
    }
    bindings = next
    if node_index < pattern.edges.length() {
      let edge_pattern = pattern.edges[node_index]
      let target_var = pattern.nodes[node_index + 1].variable
      let after_edge : Array[@hashmap.HashMap[String, Entity]] = []
      for binding in bindings {
        let current = match binding.get(node_pattern.variable) { Some(Node(id)) => id; _ => continue }
        let initial_relations : @hashmap.HashMap[Int64, Bool] = @hashmap.HashMap([])
        let mut initial_depth = 0
        let mut initial_binding = binding
        match edge_pattern.variable {
          Some(name) => match binding.get(name) {
            Some(Entity::Edge(edge_id)) => {
              budget.track_relationship(edge_id)
              if !edge_matches(graph, edge_id, current, edge_pattern) { continue }
              let edge = graph.edge(edge_id) catch { _ => continue }
              initial_binding = clone_binding(binding)
              initial_binding.set(target_var, Entity::Node(edge.to))
              initial_relations.set(edge_id, true)
              initial_depth = 1
            }
            _ => ()
          }
          None => ()
        }
        walk_paths(
          graph,
          if initial_depth == 1 {
            match initial_binding.get(target_var) { Some(Node(id)) => id; _ => current }
          } else {
            current
          },
          edge_pattern,
          target_var,
          initial_binding,
          initial_depth,
          initial_relations,
          after_edge,
          budget,
          limit,
        )
        match limit {
          Some(value) if after_edge.length() >= value => break
          _ => ()
        }
      }
      bindings = after_edge
    }
    match limit {
      Some(value) if bindings.length() >= value => break
      _ => ()
    }
  }
  bindings
}

fn contains_aggregate(expr : Expr) -> Bool {
  match expr {
    Function(name, _) if name == "COUNT" || name == "SUM" || name == "AVG" || name == "MIN" || name == "MAX" => true
    Function(_, args) => args.any(fn(arg) { contains_aggregate(arg) })
    Prop(inner, _) => contains_aggregate(inner)
    Not(inner) => contains_aggregate(inner)
    Eq(left, right) | Ne(left, right) | Lt(left, right) | Le(left, right) | Gt(left, right) | Ge(left, right) |
    Add(left, right) | Sub(left, right) | Mul(left, right) | Div(left, right) | And(left, right) | Or(left, right) => contains_aggregate(left) || contains_aggregate(right)
    _ => false
  }
}

fn aggregate_value(
  graph : @core.Graph,
  bindings : Array[@hashmap.HashMap[String, Entity]],
  expr : Expr,
) -> @core.Value raise QueryError {
  match expr {
    Function(name, args) => {
      if name == "COUNT" && args.length() == 0 { return @core.Int(bindings.length().to_int64()) }
      if args.length() != 1 { raise QueryError::Type(name + " expects one argument") }
      let values : Array[@core.Value] = []
      for binding in bindings {
        let value = eval_expr(graph, binding, args[0])
        if name == "COUNT" {
          if value != @core.Null { values.push(value) }
        } else {
          values.push(value)
        }
      }
      match name {
        "COUNT" => @core.Int(values.length().to_int64())
        "SUM" | "AVG" => {
          let mut total = 0.0
          for value in values { total += value.as_float() catch { _ => raise QueryError::Type("aggregate expects numbers") } }
          @core.Float(if name == "AVG" && values.length() > 0 { total / values.length().to_double() } else { total })
        }
        "MIN" | "MAX" => {
          if values.length() == 0 { return @core.Null }
          let mut result = values[0]
          for value in values {
            let order = @core.compare_values(value, result)
            if (name == "MIN" && order < 0) || (name == "MAX" && order > 0) { result = value }
          }
          result
        }
        _ => raise QueryError::Aggregate(name)
      }
    }
    _ => raise QueryError::Aggregate("expected aggregate function")
  }
}

fn project_rows(
  graph : @core.Graph,
  bindings : Array[@hashmap.HashMap[String, Entity]],
  items : Array[ReturnItem],
) -> Array[Row] raise QueryError {
  let columns = items.map(fn(item) { match item.as_name { Some(name) => name; None => expr_name(item.expr) } })
  let aggregate = items.any(fn(item) { contains_aggregate(item.expr) })
  let rows : Array[Row] = []
  if !aggregate {
    for binding in bindings {
      let values = items.map(fn(item) -> @core.Value raise QueryError { eval_expr(graph, binding, item.expr) })
      rows.push(Row::{ columns, values })
    }
    return rows
  }
  let groups : @hashmap.HashMap[String, Array[@hashmap.HashMap[String, Entity]]] = @hashmap.HashMap([])
  let order : Array[String] = []
  for binding in bindings {
    let key_parts : Array[String] = []
    for item in items {
      if !contains_aggregate(item.expr) {
        let value = eval_expr(graph, binding, item.expr)
        key_parts.push(value.index_key())
      }
    }
    let key = key_parts.join("|")
    if !groups.contains(key) {
      groups.set(key, [])
      order.push(key)
    }
    let group = match groups.get(key) { Some(group) => group; None => [] }
    group.push(binding)
    groups.set(key, group)
  }
  if order.length() == 0 && items.all(fn(item) { contains_aggregate(item.expr) }) {
    order.push("")
    groups.set("", [])
  }
  for key in order {
    let group = match groups.get(key) { Some(group) => group; None => [] }
    let values = items.map(fn(item) -> @core.Value raise QueryError {
      if contains_aggregate(item.expr) { aggregate_value(graph, group, item.expr) } else { eval_expr(graph, group[0], item.expr) }
    })
    rows.push(Row::{ columns, values })
  }
  rows
}

fn[T : Eq] index_of(values : Array[T], target : T) -> Int {
  for i in 0..<values.length() { if values[i] == target { return i } }
  -1
}

fn sort_rows(rows : Array[Row], ordering : Array[(String, Bool)]) -> Array[Row] {
  let result = rows
  for i in 1..<result.length() {
    let current = result[i]
    let mut j = i
    while j > 0 {
      let previous = result[j - 1]
      let mut order = 0
      for (name, descending) in ordering {
        let left_index = index_of(previous.columns, name)
        let right_index = index_of(current.columns, name)
        if left_index >= 0 && right_index >= 0 {
          order = @core.compare_values(previous.values[left_index], current.values[right_index])
          if descending { order = -order }
          if order != 0 { break }
        }
      }
      if order <= 0 { break }
      result[j] = previous
      j -= 1
    }
    result[j] = current
  }
  result
}

fn binding_matches(
  graph : @core.Graph,
  binding : @hashmap.HashMap[String, Entity],
  expr : Expr,
) -> Bool {
  let value = eval_expr(graph, binding, expr) catch { _ => return false }
  truth(value) catch { _ => false }
}


fn create_pattern(graph : @core.Graph, pattern : Pattern, binding : @hashmap.HashMap[String, Entity]) -> Unit raise QueryError {
  let ids : Array[Int64] = []
  for node_pattern in pattern.nodes {
    let id = match binding.get(node_pattern.variable) {
      Some(Node(id)) => {
        let _ = graph.node(id) catch { _ => raise QueryError::Name(node_pattern.variable) }
        id
      }
      Some(Edge(_)) => raise QueryError::Type("variable is bound to an edge: " + node_pattern.variable)
      None => {
        let id = graph.add_node(node_pattern.labels.copy(), node_pattern.props.copy())
        binding.set(node_pattern.variable, Node(id))
        id
      }
    }
    ids.push(id)
  }
  for i in 0..<pattern.edges.length() {
    let edge_pattern = pattern.edges[i]
    let from = ids[i]
    let to = ids[i + 1]
    let kind = match edge_pattern.kind { Some(kind) => kind; None => "" }
    let edge_id = graph.add_edge(from, to, kind, edge_pattern.props.copy()) catch { error =>
      raise QueryError::Type(error.to_string())
    }
    match edge_pattern.variable {
      Some(name) => binding.set(name, Edge(edge_id))
      None => ()
    }
  }
}

fn find_matching_node(graph : @core.Graph, pattern : NodePattern) -> Int64? {
  for entry in graph.nodes {
    if node_matches(graph, entry.0, pattern) { return Some(entry.0) }
  }
  None
}

fn merge_pattern(graph : @core.Graph, pattern : Pattern, binding : @hashmap.HashMap[String, Entity]) -> Unit raise QueryError {
  if pattern.nodes.length() != 1 || pattern.edges.length() != 0 {
    raise QueryError::Type("MERGE supports a single node pattern")
  }
  let node_pattern = pattern.nodes[0]
  if binding.get(node_pattern.variable) is Some(_) { return }
  match find_matching_node(graph, node_pattern) {
    Some(id) => binding.set(node_pattern.variable, Node(id))
    None => {
      let id = graph.add_node(node_pattern.labels.copy(), node_pattern.props.copy())
      binding.set(node_pattern.variable, Node(id))
    }
  }
}

fn apply_set_item(graph : @core.Graph, binding : @hashmap.HashMap[String, Entity], item : SetItem) -> Unit raise QueryError {
  let entity = match binding.get(item.variable) {
    Some(entity) => entity
    None => raise QueryError::Name(item.variable)
  }
  let value = eval_expr(graph, binding, item.value)
  match entity {
    Node(id) => graph.set_node_prop(id, item.prop, value) catch { error => raise QueryError::Name(error.to_string()) }
    Edge(id) => graph.set_edge_prop(id, item.prop, value) catch { error => raise QueryError::Name(error.to_string()) }
  }
}

fn apply_delete_item(graph : @core.Graph, binding : @hashmap.HashMap[String, Entity], item : DeleteItem) -> Unit raise QueryError {
  let entity = match binding.get(item.variable) {
    Some(entity) => entity
    None => raise QueryError::Name(item.variable)
  }
  match entity {
    Node(id) => {
      if !item.detach && graph.has_edges(id) {
        raise QueryError::Type("node " + id.to_string() + " still has relationships; use DETACH DELETE")
      }
      graph.remove_node(id) catch { error => raise QueryError::Name(error.to_string()) }
    }
    Edge(id) => graph.remove_edge(id) catch { error => raise QueryError::Name(error.to_string()) }
  }
}

pub fn execute(graph : @core.Graph, clauses : Array[Clause]) -> Array[Row] raise QueryError {
  execute_with_options(graph, clauses, ExecuteOptions::default())
}

pub fn execute_with_options(
  graph : @core.Graph,
  clauses : Array[Clause],
  options : ExecuteOptions,
) -> Array[Row] raise QueryError {
  let mut bindings = [empty_binding()]
  let mut return_items : Array[ReturnItem]? = None
  let mut ordering : Array[(String, Bool)] = []
  let mut limit : Int? = None
  let mut needs_full_scan = false
  for clause in clauses {
    match clause {
      Return(items) => {
        if items.any(fn(item) { contains_aggregate(item.expr) }) { needs_full_scan = true }
        return_items = Some(items)
      }
      OrderBy(items) => {
        ordering = items
        needs_full_scan = true
      }
      Limit(value) => limit = Some(value)
      _ => ()
    }
  }
  let has_write = clauses.any(fn(clause) {
    match clause {
      Create(_) | Merge(_) | Set(_) | Delete(_) => true
      _ => false
    }
  })
  let items = match return_items {
    Some(items) => items
    None => if has_write { [] } else { raise QueryError::NoReturn }
  }
  let early_limit = if needs_full_scan { None } else { limit }
  let match_limit = if clauses.any(fn(clause) { match clause { Where(_) => true; _ => false } }) {
    None
  } else {
    early_limit
  }
  let budget = MatchBudget::new(options)
  for clause in clauses {
    match clause {
      Match(patterns) => {
        if early_limit == Some(0) {
          bindings = []
        } else {
          for pattern in patterns {
            bindings = match_pattern(graph, pattern, bindings, budget, match_limit)
          }
        }
      }
      Where(expr) => {
        bindings = bindings.filter(fn(binding) { binding_matches(graph, binding, expr) })
        match early_limit {
          Some(value) => bindings = bindings[0:value.min(bindings.length())].to_owned()
          None => ()
        }
      }
      Create(patterns) => {
        for binding in bindings {
          for pattern in patterns {
            create_pattern(graph, pattern, binding)
          }
        }
      }
      Merge(pattern) => {
        for binding in bindings {
          merge_pattern(graph, pattern, binding)
        }
      }
      Set(assignments) => {
        for binding in bindings {
          for item in assignments {
            apply_set_item(graph, binding, item)
          }
        }
      }
      Delete(targets) => {
        for binding in bindings {
          for item in targets {
            apply_delete_item(graph, binding, item)
          }
        }
      }
      _ => ()
    }
  }
  if items.length() == 0 {
    return []
  }
  let rows = project_rows(graph, bindings, items)
  let sorted = if ordering.length() > 0 { sort_rows(rows, ordering) } else { rows }
  match limit {
    Some(value) => sorted[0:value.min(sorted.length())].to_owned()
    None => sorted
  }
}

pub fn explain(graph : @core.Graph, clauses : Array[Clause]) -> QueryPlan {
  let mut index_used = false
  let mut estimated_rows = graph.nodes.length()
  let mut label = ""
  let steps : Array[String] = []
  for clause in clauses {
    match clause {
      Match(patterns) => {
        if patterns.length() > 0 && patterns[0].nodes.length() > 0 {
          let node = patterns[0].nodes[0]
          if node.labels.length() > 0 {
            label = node.labels[0]
            estimated_rows = graph.nodes_with_label(label).length()
            index_used = true
            for entry in node.props {
              if graph.nodes_with_property(label, entry.0, entry.1).length() < estimated_rows {
                estimated_rows = graph.nodes_with_property(label, entry.0, entry.1).length()
              }
            }
          }
        }
        steps.push(if index_used { "INDEX_SEEK " + label } else { "ALL_NODES_SCAN" })
        steps.push("EXPAND_OUTGOING")
      }
      Where(_) => steps.push("FILTER_WHERE")
      Return(_) => steps.push("PROJECT_RETURN")
      OrderBy(_) => steps.push("ORDER_BY")
      Limit(_) => steps.push("LIMIT")
      Create(_) => steps.push("CREATE")
      Merge(_) => steps.push("MERGE")
      Set(_) => steps.push("SET_PROPERTIES")
      Delete(_) => steps.push("DELETE")
    }
  }
  QueryPlan::{ steps, estimated_rows, index_used }
}

pub extend Entity with Eq::{equal, not_equal}
pub extend Entity with @debug.Debug::{to_repr}
