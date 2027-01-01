import nodeAssert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { createRuntime } from "../web/runtime.js";

const module = await WebAssembly.compile(await readFile(new URL("../web/main.wasm", import.meta.url)));
const runtime = createRuntime(module);
const nodesCsv = await readFile(new URL("../fixtures/nodes.csv", import.meta.url), "utf8");
const edgesCsv = await readFile(new URL("../fixtures/edges.csv", import.meta.url), "utf8");

let passed = 0;
let failed = 0;

function run(argv) {
  const result = runtime.run(argv);
  if (result.exitCode !== null && result.exitCode !== 0) {
    throw new Error(`WASM exited with ${result.exitCode}: ${result.stderr}`);
  }
  return JSON.parse(result.stdout);
}

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

function equal(actual, expected, message) {
  try {
    nodeAssert.deepStrictEqual(actual, expected);
  } catch {
    throw new Error(`${message}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
  }
}

async function test(name, body) {
  try {
    await body();
    passed += 1;
    console.log(`ok ${passed + failed} - ${name}`);
  } catch (error) {
    failed += 1;
    console.error(`not ok ${passed + failed} - ${name}`);
    console.error(`  ${error.message}`);
  }
}

await test("旧 v1 graph 协议保持 4 节点 3 边", () => {
  const graph = run(["moongraph-web-v1", "graph"]);
  equal(graph.nodes.length, 4, "节点数");
  equal(graph.edges.length, 3, "边数");
});

await test("旧 v1 query 协议保持列与行", () => {
  const result = run(["moongraph-web-v1", "query", "MATCH (u:User)-[r:RATED]->(m:Movie) WHERE r.rating >= 4 RETURN m.title AS title ORDER BY title ASC"]);
  equal(result.columns, ["title"], "列名");
  equal(result.rows, [["Inception"], ["Matrix"]], "查询行");
});

await test("旧 v1 algo 协议保持 PageRank 与 BFS", () => {
  const result = run(["moongraph-web-v1", "algo", "pagerank", "20"]);
  equal(result.ranks.length, 4, "PageRank 条目数");
  const bfs = run(["moongraph-web-v1", "algo", "bfs", "1"]);
  equal(bfs.order, ["1", "3", "4"], "旧 BFS 顺序");
});

await test("v2 graph 返回协议、计数与空错误", () => {
  const graph = run(["moongraph-web-v2", "graph"]);
  equal(graph.protocol, "moongraph-web-v2", "协议名");
  equal(graph.counts, { nodes: 4, edges: 3 }, "图计数");
  equal(graph.errors, [], "错误列表");
});

await test("CSV 导入在 MoonBit 核心构建图并保留属性", () => {
  const graph = run(["moongraph-web-v2", "import-csv", nodesCsv, edgesCsv]);
  equal(graph.protocol, "moongraph-web-v2", "协议名");
  equal(graph.counts, { nodes: 4, edges: 3 }, "导入计数");
  equal(graph.errors, [], "导入错误");
  const alice = graph.nodes.find((node) => node.id === "1");
  const rated = graph.edges.find((edge) => edge.id === "1");
  equal(alice.labels, ["User"], "Alice labels");
  equal(alice.props.name, "Alice", "Alice name 属性");
  equal(alice.props.age, 30, "Alice age 属性");
  equal(rated.kind, "RATED", "关系类型");
  equal(rated.props.rating, 5, "关系属性");
});

await test("JSON 图导入可往返且保留节点与边", () => {
  const original = run(["moongraph-web-v2", "graph"]);
  const imported = run(["moongraph-web-v2", "import-json", JSON.stringify(original)]);
  equal(imported.counts, original.counts, "往返计数");
  equal(imported.errors, [], "往返错误");
  equal(imported.nodes.find((node) => node.id === "1").props.name, "Alice", "往返节点属性");
  equal(imported.edges.find((edge) => edge.id === "1").props.rating, "5", "往返边属性");
  const viaCsvCommand = run(["moongraph-web-v2", "import-csv", JSON.stringify(original)]);
  equal(viaCsvCommand.counts, original.counts, "import-csv 单 JSON 参数计数");
  equal(viaCsvCommand.errors, [], "import-csv 单 JSON 参数错误");
});

await test("v2 在 2^53 以上保持 ID 与 Int64 属性查询、往返和高亮精确", () => {
  const nodeId = "9007199254740993";
  const goalId = "9007199254740995";
  const edgeId = "9007199254740997";
  const fixture = {
    nodes: [
      { id: nodeId, labels: ["Big"], props: { external: nodeId }, int_props: ["external"] },
      { id: goalId, labels: ["Big"], props: { external: goalId }, int_props: ["external"] },
    ],
    edges: [{ id: edgeId, from: nodeId, to: goalId, kind: "E", props: { weight: "9007199254740999" }, int_props: ["weight"] }],
  };
  const imported = run(["moongraph-web-v2", "import-json", JSON.stringify(fixture)]);
  equal(imported.errors, [], "大整数导入错误");
  equal(imported.nodes[0].id, nodeId, "大整数节点 ID");
  equal(imported.nodes[0].props.external, nodeId, "大整数节点属性");
  equal(imported.edges[0].id, edgeId, "大整数关系 ID");
  const result = run([
    "moongraph-web-v2",
    "query",
    JSON.stringify(imported),
    `MATCH (n:Big {external: ${nodeId}})-[r:E]->(m:Big) RETURN id(n) AS node_id, id(r) AS edge_id, n.external AS external`,
  ]);
  equal(result.rows, [[nodeId, edgeId, nodeId]], "大整数查询行");
  equal(result.highlight.node_ids, [nodeId], "大整数节点高亮");
  equal(result.highlight.edge_ids, [edgeId], "大整数关系高亮");
  const shortest = run(["moongraph-web-v2", "algo", JSON.stringify(imported), "shortest", JSON.stringify({ start: nodeId, goal: goalId })]);
  equal(shortest.result.path, [nodeId, goalId], "大整数最短路径");
});

await test("v2 往返区分字符串 123 与标记的 Int64 123", () => {
  const fixture = {
    nodes: [{
      id: "1",
      labels: ["Typed"],
      props: { code: "123", external: "123", mixed: ["123", "x", "9007199254740993"] },
      int_props: ["external"],
      int_list_indices: { mixed: [[0], [2]] },
    }],
    edges: [],
  };
  const imported = run(["moongraph-web-v2", "import-json", JSON.stringify(fixture)]);
  equal(imported.errors, [], "类型标记导入错误");
  equal(imported.nodes[0].props.code, "123", "普通字符串保持字符串");
  equal(imported.nodes[0].props.external, "123", "标记 Int64 输出为字符串");
  equal(imported.nodes[0].int_props, ["external"], "Int64 类型元数据");
  equal(imported.nodes[0].props.mixed, ["123", "x", "9007199254740993"], "混合列表保持字符串线格式");
  equal(imported.nodes[0].int_list_indices, { mixed: [[0], [2]] }, "混合列表 Int 索引元数据");
  const result = run(["moongraph-web-v2", "query", JSON.stringify(imported), "MATCH (n:Typed {code: '123', external: 123}) RETURN n.code AS code, n.external AS external"]);
  equal(result.rows, [["123", "123"]], "字符串与整数分别匹配");
});

await test("v2 query 返回真实 QueryPlan 与耗时", () => {
  const graph = run(["moongraph-web-v2", "graph"]);
  const result = run(["moongraph-web-v2", "query", JSON.stringify(graph), "MATCH (u:User {name: 'Alice'}) RETURN u.name AS name"]);
  equal(result.protocol, "moongraph-web-v2", "协议名");
  equal(result.columns, ["name"], "列名");
  equal(result.rows, [["Alice"]], "查询行");
  equal(result.plan.index_used, true, "索引使用");
  equal(result.plan.estimated_rows, 1, "估计行数");
  assert(result.plan.steps.includes("INDEX_SEEK User"), "计划缺少索引步骤");
  assert(Number.isFinite(result.elapsed_us) && result.elapsed_us >= 0, "耗时必须是非负数");
});

await test("查询结果为图中节点与边提供行级高亮数据", () => {
  const graph = run(["moongraph-web-v2", "graph"]);
  const result = run([
    "moongraph-web-v2",
    "query",
    JSON.stringify(graph),
    "MATCH (u:User)-[r:RATED]->(m:Movie) WHERE r.rating >= 4 RETURN id(u) AS user_node_id, id(r) AS edge_id, id(m) AS movie_node_id, m.title AS title ORDER BY title ASC",
  ]);
  equal(result.rows.length, 2, "结果行数");
  equal(result.row_highlights[0].node_ids.sort(), ["1", "4"], "Inception 行节点高亮");
  equal(result.row_highlights[0].edge_ids, ["2"], "Inception 行边高亮");
  equal(result.row_highlights[1].node_ids.sort(), ["1", "3"], "Matrix 行节点高亮");
  equal(result.row_highlights[1].edge_ids, ["1"], "Matrix 行边高亮");
  equal(result.highlight.node_ids.sort(), ["1", "3", "4"], "汇总节点高亮");
  equal(result.highlight.edge_ids.sort(), ["1", "2"], "汇总边高亮");
});

await test("空结果仍保留 RETURN 列名", () => {
  const graph = run(["moongraph-web-v2", "graph"]);
  const result = run(["moongraph-web-v2", "query", JSON.stringify(graph), "MATCH (m:Movie {title: 'Missing'}) RETURN m.title AS title, id(m) AS movie_node_id"]);
  equal(result.columns, ["title", "movie_node_id"], "空结果列名");
  equal(result.rows, [], "空结果行");
  equal(result.highlight, { node_ids: [], edge_ids: [] }, "空结果高亮");
});

await test("v2 shortest 算法返回真实路径与高亮", () => {
  const graph = run(["moongraph-web-v2", "graph"]);
  const result = run(["moongraph-web-v2", "algo", JSON.stringify(graph), "shortest", JSON.stringify({ start: "1", goal: "4" })]);
  equal(result.name, "shortest", "算法名");
  equal(result.result.path, ["1", "4"], "最短路径");
  equal(result.highlight.node_ids, ["1", "4"], "路径高亮");
});

await test("v2 BFS 与连通分量返回真实结果", () => {
  const graph = run(["moongraph-web-v2", "graph"]);
  const bfs = run(["moongraph-web-v2", "algo", JSON.stringify(graph), "bfs", JSON.stringify({ start: "1" })]);
  equal(bfs.result.order, ["1", "3", "4"], "BFS 顺序");
  const components = run(["moongraph-web-v2", "algo", JSON.stringify(graph), "components", "{}"]);
  equal(components.result.components, [["1", "2", "3", "4"]], "弱连通分量");
});

await test("v2 PageRank 返回每个节点的真实排名", () => {
  const graph = run(["moongraph-web-v2", "graph"]);
  const result = run(["moongraph-web-v2", "algo", JSON.stringify(graph), "pagerank", JSON.stringify({ iterations: 30, damping: 0.85 })]);
  const ranks = result.result.ranks;
  equal(ranks.length, 4, "PageRank 条目数");
  const total = ranks.reduce((sum, entry) => sum + entry.rank, 0);
  assert(Math.abs(total - 1) < 1e-9, `PageRank 总和不等于 1: ${total}`);
});

await test("错误 CSV 行被报告且有效行仍可导入", () => {
  const graph = run([
    "moongraph-web-v2",
    "import-csv",
    "id,labels,propsJSON\n1,User,\"{\"\"name\"\":\"\"Alice\"\"}\"\nbad,User,{}",
    "id,from,to,kind,propsJSON\n1,1,99,RATED,\"{\"\"rating\"\":5}\"",
  ]);
  equal(graph.counts, { nodes: 1, edges: 0 }, "部分导入计数");
  assert(graph.errors.length >= 2, "应报告非法节点与缺失端点错误");
});

await test("错误 Cypher 与错误图 JSON 返回结构化错误", () => {
  const graph = run(["moongraph-web-v2", "graph"]);
  const badQuery = run(["moongraph-web-v2", "query", JSON.stringify(graph), "MATCH ("]);
  assert(typeof badQuery.error === "string" && badQuery.error.length > 0, "Cypher 错误缺失");
  const badGraph = run(["moongraph-web-v2", "import-json", "{not json"]);
  assert(Array.isArray(badGraph.errors) && badGraph.errors.length > 0, "图 JSON 错误缺失");
});

await test("v2 mutate 执行写入 Cypher 并返回更新后的图", () => {
  const graph = run(["moongraph-web-v2", "graph"]);
  const result = run([
    "moongraph-web-v2",
    "mutate",
    JSON.stringify(graph),
    "MATCH (u:User {name: 'Alice'}) CREATE (u)-[:FOLLOWS {since: 2026}]->(v:User {name: 'Dana'}) RETURN v.name AS name",
  ]);
  equal(result.command, "mutate", "mutate 命令名");
  equal(result.rows, [["Dana"]], "mutate 返回行");
  equal(result.counts, { nodes: 5, edges: 4 }, "mutate 后的图计数");
  const created = result.nodes.find((node) => node.name === "Dana");
  assert(created && created.labels.includes("User"), "新节点未出现在更新后的图中");
});

console.log(`${passed} passed, ${failed} failed`);
if (failed > 0) process.exitCode = 1;
