import { readFile } from "node:fs/promises";
import { createRuntime } from "../web/runtime.js";

const module = await WebAssembly.compile(await readFile(new URL("../web/main.wasm", import.meta.url)));
const runtime = createRuntime(module);
const graph = JSON.parse(runtime.run(["moongraph-web-v1", "graph"]).stdout);
if (graph.nodes.length !== 4 || graph.edges.length !== 3) throw new Error("WASM graph contract failed");
const result = JSON.parse(runtime.run(["moongraph-web-v1", "query", "MATCH (u:User)-[r:RATED]->(m:Movie) WHERE r.rating >= 4 RETURN m.title AS title ORDER BY title ASC"]).stdout);
if (result.rows.length !== 2 || result.rows[0][0] !== "Inception" || result.rows[1][0] !== "Matrix") {
  throw new Error("WASM Cypher contract failed");
}
const ranks = JSON.parse(runtime.run(["moongraph-web-v1", "algo", "pagerank", "20"]).stdout);
if (ranks.ranks.length !== 4) throw new Error("WASM PageRank contract failed");
console.log("moongraph wasm smoke: 4 nodes, 3 edges, Cypher and PageRank passed");
await import("./web_v2_node_check.mjs");
await import("./web_ui_core_check.mjs");
