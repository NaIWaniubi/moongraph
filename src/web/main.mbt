fn main {
  let args = @env.args()
  if args.length() < 1 {
    println("{\"protocol\":\"moongraph-web-v2\",\"error\":\"missing protocol\"}")
    return
  }
  match args[0] {
    "moongraph-web-v1" => run_legacy(args)
    "moongraph-web-v2" => run_v2(args)
    _ => println("{\"protocol\":\"moongraph-web-v2\",\"error\":\"unknown protocol\"}")
  }
}
