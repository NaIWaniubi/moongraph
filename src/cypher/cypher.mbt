fn chars_to_string(chars : ArrayView[Char]) -> String {
  let out = StringBuilder::StringBuilder()
  out.write_iter(chars.iter())
  out.to_string()
}

pub(all) struct NodePattern {
  variable : String
  labels : Array[String]
  props : @hashmap.HashMap[String, @core.Value]
} derive(Debug)

pub(all) struct EdgePattern {
  variable : String?
  kind : String?
  props : @hashmap.HashMap[String, @core.Value]
  min : Int
  max : Int
} derive(Debug)

pub(all) struct Pattern {
  nodes : Array[NodePattern]
  edges : Array[EdgePattern]
} derive(Debug)

pub(all) enum Expr {
  Var(String)
  Prop(Expr, String)
  Literal(@core.Value)
  Eq(Expr, Expr)
  Ne(Expr, Expr)
  Lt(Expr, Expr)
  Le(Expr, Expr)
  Gt(Expr, Expr)
  Ge(Expr, Expr)
  Add(Expr, Expr)
  Sub(Expr, Expr)
  Mul(Expr, Expr)
  Div(Expr, Expr)
  And(Expr, Expr)
  Or(Expr, Expr)
  Not(Expr)
  Function(String, Array[Expr])
} derive(Eq, Debug)

pub(all) struct ReturnItem {
  expr : Expr
  as_name : String?
} derive(Eq, Debug)

pub(all) struct SetItem {
  variable : String
  prop : String
  value : Expr
} derive(Eq, Debug)

pub(all) struct DeleteItem {
  variable : String
  detach : Bool
} derive(Eq, Debug)

pub(all) enum Clause {
  Match(Array[Pattern])
  Where(Expr)
  Return(Array[ReturnItem])
  OrderBy(Array[(String, Bool)])
  Limit(Int)
  Create(Array[Pattern])
  Merge(Pattern)
  Set(Array[SetItem])
  Delete(Array[DeleteItem])
} derive(Debug)

pub(all) struct Row {
  columns : Array[String]
  values : Array[@core.Value]
} derive(Eq, Debug)

pub(all) struct ExecuteOptions {
  max_depth : Int
  max_expansions : Int
  max_results : Int
  max_relationships : Int
} derive(Eq, Debug)

pub fn ExecuteOptions::default() -> ExecuteOptions {
  { max_depth: 128, max_expansions: 10_000, max_results: 10_000, max_relationships: 10_000 }
}

pub(all) suberror ParseError {
  Failure(String, Int)
} derive(Eq, Debug)

pub impl Show for ParseError with fn output(self : ParseError, logger : &Logger) -> Unit {
  match self {
    Failure(message, offset) => {
      logger.write_string(message)
      logger.write_string(" at token ")
      logger.write_string(offset.to_string())
    }
  }
}

pub(all) suberror QueryError {
  Type(String)
  Name(String)
  Aggregate(String)
  NoReturn
  DepthLimit(Int)
  Budget(String)
} derive(Eq, Debug)

pub impl Show for QueryError with fn output(self : QueryError, logger : &Logger) -> Unit {
  match self {
    Type(message) => { logger.write_string("type error: "); logger.write_string(message) }
    Name(name) => { logger.write_string("unknown name: "); logger.write_string(name) }
    Aggregate(message) => { logger.write_string("aggregate error: "); logger.write_string(message) }
    NoReturn => logger.write_string("query has no RETURN clause")
    DepthLimit(limit) => { logger.write_string("path depth limit exceeded: "); logger.write_string(limit.to_string()) }
    Budget(kind) => { logger.write_string("query budget exceeded: "); logger.write_string(kind) }
  }
}

pub(all) struct QueryPlan {
  steps : Array[String]
  estimated_rows : Int
  index_used : Bool
} derive(Eq, Debug)

pub(all) enum Token {
  Ident(String)
  Integer(Int64)
  Float(Double)
  String(String)
  LParen
  RParen
  LBracket
  RBracket
  LBrace
  RBrace
  Colon
  Comma
  Dot
  Star
  Dash
  Arrow
  Eq
  Ne
  Lt
  Le
  Gt
  Ge
  Plus
  Slash
  Pipe
  Eof
} derive(Eq, Debug)

pub(all) struct Parser {
  tokens : Array[Token]
  mut pos : Int
  mut anon : Int
} derive(Debug)

fn Parser::peek(self : Parser) -> Token {
  if self.pos < self.tokens.length() { self.tokens[self.pos] } else { Eof }
}

fn Parser::take(self : Parser) -> Token {
  let token = self.peek()
  if self.pos < self.tokens.length() { self.pos += 1 }
  token
}

fn Parser::error(self : Parser, message : String) -> ParseError {
  ParseError::Failure(message, self.pos)
}

fn Parser::accept(self : Parser, token : Token) -> Bool {
  if self.peek() == token { self.pos += 1; true } else { false }
}

fn Parser::expect(self : Parser, token : Token, message : String) -> Unit raise ParseError {
  if !self.accept(token) { raise self.error(message) }
}

fn Parser::keyword(self : Parser, word : String) -> Bool {
  match self.peek() {
    Ident(value) if value.to_upper() == word => true
    _ => false
  }
}

fn Parser::accept_keyword(self : Parser, word : String) -> Bool {
  if self.keyword(word) { self.pos += 1; true } else { false }
}

fn Parser::expect_keyword(self : Parser, word : String) -> Unit raise ParseError {
  if !self.accept_keyword(word) { raise self.error("expected " + word) }
}

fn Parser::ident(self : Parser) -> String raise ParseError {
  match self.take() {
    Ident(value) => value
    _ => raise self.error("expected identifier")
  }
}

fn tokenize(input : String) -> Array[Token] raise ParseError {
  let chars = input.to_array()
  let tokens : Array[Token] = []
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == ' ' || c == '\t' || c == '\r' || c == '\n' { i += 1; continue }
    if c == '(' { tokens.push(LParen); i += 1 }
    else if c == ')' { tokens.push(RParen); i += 1 }
    else if c == '[' { tokens.push(LBracket); i += 1 }
    else if c == ']' { tokens.push(RBracket); i += 1 }
    else if c == '{' { tokens.push(LBrace); i += 1 }
    else if c == '}' { tokens.push(RBrace); i += 1 }
    else if c == ':' { tokens.push(Colon); i += 1 }
    else if c == ',' { tokens.push(Comma); i += 1 }
    else if c == '.' { tokens.push(Dot); i += 1 }
    else if c == '*' { tokens.push(Star); i += 1 }
    else if c == '+' { tokens.push(Plus); i += 1 }
    else if c == '/' { tokens.push(Slash); i += 1 }
    else if c == '|' { tokens.push(Pipe); i += 1 }
    else if c == '-' {
      if i + 1 < chars.length() && chars[i + 1] == '>' { tokens.push(Arrow); i += 2 } else { tokens.push(Dash); i += 1 }
    } else if c == '=' { tokens.push(Eq); i += 1 }
    else if c == '<' {
      if i + 1 < chars.length() && chars[i + 1] == '=' { tokens.push(Le); i += 2 }
      else if i + 1 < chars.length() && chars[i + 1] == '>' { tokens.push(Ne); i += 2 }
      else { tokens.push(Lt); i += 1 }
    } else if c == '>' {
      if i + 1 < chars.length() && chars[i + 1] == '=' { tokens.push(Ge); i += 2 } else { tokens.push(Gt); i += 1 }
    } else if c == '!' && i + 1 < chars.length() && chars[i + 1] == '=' { tokens.push(Ne); i += 2 }
    else if c == '"' || c == '\'' {
      let quote = c
      i += 1
      let out : Array[Char] = []
      while i < chars.length() && chars[i] != quote {
        if chars[i] == '\\' && i + 1 < chars.length() {
          i += 1
          match chars[i] { 'n' => out.push('\n'); 't' => out.push('\t'); _ => out.push(chars[i]) }
        } else {
          out.push(chars[i])
        }
        i += 1
      }
      if i >= chars.length() { raise ParseError::Failure("unterminated string", i) }
      i += 1
      tokens.push(String(chars_to_string(out)))
    } else if (c >= '0' && c <= '9') || (c == '-' && i + 1 < chars.length() && chars[i + 1] >= '0' && chars[i + 1] <= '9') {
      let start = i
      if c == '-' { i += 1 }
      while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' { i += 1 }
      let mut float = false
      if i + 1 < chars.length() && chars[i] == '.' && chars[i + 1] >= '0' && chars[i + 1] <= '9' {
        float = true
        i += 1
        while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' { i += 1 }
      }
      if i < chars.length() && (chars[i] == 'e' || chars[i] == 'E') {
        float = true
        i += 1
        if i < chars.length() && (chars[i] == '+' || chars[i] == '-') { i += 1 }
        while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' { i += 1 }
      }
      let text = chars_to_string(chars[start:i])
      if float { tokens.push(Float(@string.parse_double(text) catch { _ => raise ParseError::Failure("invalid number", start) })) }
      else { tokens.push(Integer(@string.parse_int64(text) catch { _ => raise ParseError::Failure("invalid integer", start) })) }
    } else if (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '_' {
      let start = i
      while i < chars.length() {
        let value = chars[i].to_int()
        if (value >= 65 && value <= 90) || (value >= 97 && value <= 122) || (value >= 48 && value <= 57) || chars[i] == '_' { i += 1 } else { break }
      }
      tokens.push(Ident(chars_to_string(chars[start:i])))
    } else {
      raise ParseError::Failure("unexpected character", i)
    }
  }
  tokens.push(Eof)
  tokens
}

fn Parser::literal(self : Parser) -> @core.Value raise ParseError {
  match self.take() {
    Integer(value) => @core.Int(value)
    Float(value) => @core.Float(value)
    String(value) => @core.Str(value)
    Ident(value) => match value.to_upper() {
      "TRUE" => @core.Bool(true)
      "FALSE" => @core.Bool(false)
      "NULL" => @core.Null
      _ => raise self.error("expected literal")
    }
    _ => raise self.error("expected literal")
  }
}

fn is_ident(token : Token) -> Bool {
  match token { Ident(_) => true; _ => false }
}

fn is_integer(token : Token) -> Bool {
  match token { Integer(_) => true; _ => false }
}

fn Parser::node_pattern(self : Parser) -> NodePattern raise ParseError {
  self.expect(LParen, "expected (")
  let mut variable = ""
  if is_ident(self.peek()) {
    let saved = self.pos
    let name = self.ident()
    if self.peek() == Colon || self.peek() == LBrace || self.peek() == RParen { variable = name } else { self.pos = saved }
  }
  if variable == "" {
    self.anon += 1
    variable = "__anon_" + self.anon.to_string()
  }
  let labels : Array[String] = []
  while self.accept(Colon) { labels.push(self.ident()) }
  let props : @hashmap.HashMap[String, @core.Value] = @hashmap.HashMap([])
  if self.accept(LBrace) {
    while self.peek() != RBrace && self.peek() != Eof {
      let key = self.ident()
      self.expect(Colon, "expected : in property map")
      props.set(key, self.literal())
      if !self.accept(Comma) { break }
    }
    self.expect(RBrace, "expected }")
  }
  self.expect(RParen, "expected )")
  NodePattern::{ variable, labels, props }
}

fn Parser::edge_pattern(self : Parser) -> EdgePattern raise ParseError {
  self.expect(Dash, "expected -")
  let mut variable : String? = None
  let mut kind : String? = None
  let mut minimum = 1
  let mut maximum = 1
  let props : @hashmap.HashMap[String, @core.Value] = @hashmap.HashMap([])
  if self.accept(LBracket) {
    if is_ident(self.peek()) {
      let saved = self.pos
      let name = self.ident()
      if self.peek() == Colon || self.peek() == Star || self.peek() == RBracket { variable = Some(name) } else { self.pos = saved }
    }
    if self.accept(Colon) { kind = Some(self.ident()) }
    if self.accept(LBrace) {
      while self.peek() != RBrace && self.peek() != Eof {
        let key = self.ident()
        self.expect(Colon, "expected : in property map")
        props.set(key, self.literal())
        if !self.accept(Comma) { break }
      }
      self.expect(RBrace, "expected }")
    }
    if self.accept(Star) {
      minimum = 1
      maximum = minimum.max(1)
      if is_integer(self.peek()) {
        let value = self.take()
        match value { Integer(value) => { minimum = value.to_int(); maximum = value.to_int() }; _ => () }
        if self.accept(Dot) {
          self.expect(Dot, "expected ..")
          match self.take() {
            Integer(value) => maximum = value.to_int()
            _ => raise self.error("expected maximum path length")
          }
        }
      }
    }
    self.expect(RBracket, "expected ]")
  }
  self.expect(Arrow, "expected ->")
  EdgePattern::{ variable, kind, props, min: minimum.max(1), max: maximum.max(minimum) }
}

fn Parser::pattern(self : Parser) -> Pattern raise ParseError {
  let nodes = [self.node_pattern()]
  let edges : Array[EdgePattern] = []
  while self.peek() == Dash {
    edges.push(self.edge_pattern())
    nodes.push(self.node_pattern())
  }
  Pattern::{ nodes, edges }
}

fn Parser::primary(self : Parser) -> Expr raise ParseError {
  match self.take() {
    Integer(value) => Literal(@core.Int(value))
    Float(value) => Literal(@core.Float(value))
    String(value) => Literal(@core.Str(value))
    Ident(value) => {
      if self.accept(LParen) {
        let args : Array[Expr] = []
        if self.peek() != RParen {
          while true {
            args.push(self.parse_expr())
            if !self.accept(Comma) { break }
          }
        }
        self.expect(RParen, "expected )")
        Function(value.to_upper(), args)
      } else {
        match value.to_upper() {
          "TRUE" => Literal(@core.Bool(true))
          "FALSE" => Literal(@core.Bool(false))
          "NULL" => Literal(@core.Null)
          _ => Var(value)
        }
      }
    }
    LParen => {
      let expr = self.parse_expr()
      self.expect(RParen, "expected )")
      expr
    }
    _ => raise self.error("expected expression")
  }
}

fn Parser::postfix(self : Parser) -> Expr raise ParseError {
  let mut expr = self.primary()
  while self.accept(Dot) {
    let name = self.ident()
    expr = Prop(expr, name)
  }
  expr
}

fn Parser::unary(self : Parser) -> Expr raise ParseError {
  if self.accept(Dash) { return Sub(Literal(@core.Int(0L)), self.unary()) }
  if self.accept(Plus) { return self.unary() }
  self.postfix()
}

fn Parser::mul(self : Parser) -> Expr raise ParseError {
  let mut expr = self.unary()
  while true {
    if self.accept(Star) { expr = Mul(expr, self.unary()) }
    else if self.accept(Slash) { expr = Div(expr, self.unary()) }
    else { return expr }
  }
  raise self.error("unreachable")
}

fn Parser::add(self : Parser) -> Expr raise ParseError {
  let mut expr = self.mul()
  while true {
    if self.accept(Plus) { expr = Add(expr, self.mul()) }
    else if self.accept(Dash) { expr = Sub(expr, self.mul()) }
    else { return expr }
  }
  raise self.error("unreachable")
}

fn Parser::compare(self : Parser) -> Expr raise ParseError {
  let left = self.add()
  let op = if self.accept(Token::Eq) { 1 } else if self.accept(Token::Ne) { 2 } else if self.accept(Token::Lt) { 3 } else if self.accept(Token::Le) { 4 } else if self.accept(Token::Gt) { 5 } else if self.accept(Token::Ge) { 6 } else { 0 }
  match op {
    1 => Expr::Eq(left, self.compare())
    2 => Expr::Ne(left, self.compare())
    3 => Expr::Lt(left, self.compare())
    4 => Expr::Le(left, self.compare())
    5 => Expr::Gt(left, self.compare())
    6 => Expr::Ge(left, self.compare())
    _ => left
  }
}

fn Parser::parse_not(self : Parser) -> Expr raise ParseError {
  if self.accept_keyword("NOT") { Not(self.parse_not()) } else { self.compare() }
}

fn Parser::parse_and(self : Parser) -> Expr raise ParseError {
  let mut expr = self.parse_not()
  while self.accept_keyword("AND") { expr = And(expr, self.parse_not()) }
  expr
}

fn Parser::parse_or(self : Parser) -> Expr raise ParseError {
  let mut expr = self.parse_and()
  while self.accept_keyword("OR") { expr = Or(expr, self.parse_and()) }
  expr
}

fn Parser::parse_expr(self : Parser) -> Expr raise ParseError {
  self.parse_or()
}

fn Parser::return_item(self : Parser) -> ReturnItem raise ParseError {
  let expr = self.parse_expr()
  let as_name = if self.accept_keyword("AS") { Some(self.ident()) } else { None }
  ReturnItem::{ expr, as_name }
}

fn Parser::set_item(self : Parser) -> SetItem raise ParseError {
  let variable = self.ident()
  self.expect(Dot, "expected . in SET")
  let prop = self.ident()
  self.expect(Eq, "expected = in SET")
  let value = self.parse_expr()
  SetItem::{ variable, prop, value }
}

fn Parser::delete_item(self : Parser, detach : Bool) -> DeleteItem raise ParseError {
  let variable = self.ident()
  DeleteItem::{ variable, detach }
}

pub fn parse_cypher(input : String) -> Array[Clause] raise ParseError {
  let parser = Parser::{ tokens: tokenize(input), pos: 0, anon: 0 }
  let clauses : Array[Clause] = []
  while parser.peek() != Eof {
    if parser.accept_keyword("MATCH") {
      let patterns = [parser.pattern()]
      while parser.accept(Comma) { patterns.push(parser.pattern()) }
      clauses.push(Match(patterns))
    } else if parser.accept_keyword("WHERE") {
      clauses.push(Where(parser.parse_expr()))
    } else if parser.accept_keyword("RETURN") {
      let items = [parser.return_item()]
      while parser.accept(Comma) { items.push(parser.return_item()) }
      clauses.push(Return(items))
    } else if parser.accept_keyword("ORDER") {
      parser.expect_keyword("BY")
      let ordering : Array[(String, Bool)] = []
      while true {
        let name = parser.ident()
        let descending = if parser.accept_keyword("DESC") { true } else { let _ = parser.accept_keyword("ASC"); false }
        ordering.push((name, descending))
        if !parser.accept(Comma) { break }
      }
      clauses.push(OrderBy(ordering))
    } else if parser.accept_keyword("CREATE") {
      let patterns = [parser.pattern()]
      while parser.accept(Comma) { patterns.push(parser.pattern()) }
      clauses.push(Create(patterns))
    } else if parser.accept_keyword("MERGE") {
      clauses.push(Merge(parser.pattern()))
    } else if parser.accept_keyword("SET") {
      let assignments = [parser.set_item()]
      while parser.accept(Comma) { assignments.push(parser.set_item()) }
      clauses.push(Set(assignments))
    } else if parser.accept_keyword("DETACH") {
      parser.expect_keyword("DELETE")
      let targets = [parser.delete_item(true)]
      while parser.accept(Comma) { targets.push(parser.delete_item(true)) }
      clauses.push(Delete(targets))
    } else if parser.accept_keyword("DELETE") {
      let targets = [parser.delete_item(false)]
      while parser.accept(Comma) { targets.push(parser.delete_item(false)) }
      clauses.push(Delete(targets))
    } else if parser.accept_keyword("LIMIT") {
      match parser.take() {
        Integer(value) => clauses.push(Limit(value.to_int().max(0)))
        _ => raise parser.error("expected integer limit")
      }
    } else if parser.accept(Pipe) {
      parser.expect_keyword("LIMIT")
      match parser.take() {
        Integer(value) => clauses.push(Limit(value.to_int().max(0)))
        _ => raise parser.error("expected integer limit")
      }
    } else {
      raise parser.error("unexpected token")
    }
  }
  clauses
}

pub fn expr_name(expr : Expr) -> String {
  match expr {
    Var(name) => name
    Prop(inner, name) => expr_name(inner) + "." + name
    Function(name, _) => name.to_lower()
    Literal(value) => value.display()
    _ => "expr"
  }
}

pub extend NodePattern with @debug.Debug::{to_repr}
pub extend EdgePattern with @debug.Debug::{to_repr}
pub extend Pattern with @debug.Debug::{to_repr}
pub extend Expr with Eq::{equal, not_equal}
pub extend Expr with @debug.Debug::{to_repr}
pub extend SetItem with Eq::{equal, not_equal}
pub extend SetItem with @debug.Debug::{to_repr}
pub extend DeleteItem with Eq::{equal, not_equal}
pub extend DeleteItem with @debug.Debug::{to_repr}
pub extend ReturnItem with Eq::{equal, not_equal}
pub extend ReturnItem with @debug.Debug::{to_repr}
pub extend Clause with @debug.Debug::{to_repr}
pub extend Row with Eq::{equal, not_equal}
pub extend Row with @debug.Debug::{to_repr}
pub extend ParseError with Eq::{equal, not_equal}
pub extend ParseError with @debug.Debug::{to_repr}
pub extend ParseError with Show::{to_string, output}
pub extend QueryError with Eq::{equal, not_equal}
pub extend QueryError with @debug.Debug::{to_repr}
pub extend QueryError with Show::{to_string, output}
pub extend ExecuteOptions with Eq::{equal, not_equal}
pub extend ExecuteOptions with @debug.Debug::{to_repr}
pub extend QueryPlan with Eq::{equal, not_equal}
pub extend QueryPlan with @debug.Debug::{to_repr}
pub extend Token with Eq::{equal, not_equal}
pub extend Token with @debug.Debug::{to_repr}
pub extend Parser with @debug.Debug::{to_repr}
