import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import {
  algorithmArguments,
  createLayout,
  highlightForRow,
  normalizeGraphIds,
} from "../web/ui-core.mjs";

const protocol = await readFile(new URL("../src/web/protocol.mbt", import.meta.url), "utf8");
const importer = await readFile(new URL("../src/importer/importer.mbt", import.meta.url), "utf8");
const app = await readFile(new URL("../web/app.mjs", import.meta.url), "utf8");
const html = await readFile(new URL("../web/index.html", import.meta.url), "utf8");

let passed = 0;
function test(name, body) {
  body();
  passed += 1;
  console.log(`ok ${passed} - ${name}`);
}

test("web protocol serializes every Int64 value and ID as a decimal string", () => {
  assert.match(protocol, /@core\.Int\(number\) => Json::string\(number\.to_string\(\)\)/);
  assert.doesNotMatch(protocol, /@core\.Int\(number\) => @json\.to_json\(number\.to_double\(\)\)/);
  assert.doesNotMatch(protocol, /@json\.to_json\((?:node\.id|edge\.id|edge\.from|edge\.to|entry\.0|id)\)/);
  for (const expression of ["node.id", "edge.id", "edge.from", "edge.to", "entry.0"]) {
    assert.ok(protocol.includes(`Json::string(${expression}.to_string())`), `missing string serialization for ${expression}`);
  }
  assert.match(protocol, /fields\["node_ids"\] = Json::array\(sort_ids\(node_ids\)\.map\(fn\(id\) \{ Json::string\(id\.to_string\(\)\) \}\)\)/);
  assert.match(protocol, /fields\["edge_ids"\] = Json::array\(sort_ids\(edge_ids\)\.map\(fn\(id\) \{ Json::string\(id\.to_string\(\)\) \}\)\)/);
});

test("web algorithm IDs reject unsafe JSON numbers instead of converting through Double", () => {
  assert.match(protocol, /9_007_199_254_740_991|9007199254740991/);
  assert.match(protocol, /AlgorithmError::InvalidArguments/);
  assert.doesNotMatch(app, /start:\s*Number\(ui\.algoStart\.value\)/);
  assert.doesNotMatch(app, /goal:\s*Number\(ui\.algoGoal\.value\)/);
  assert.match(app, /algorithmArguments\(/);
  assert.match(html, /id="algoStart"[^>]*type="text"/);
  assert.match(html, /id="algoGoal"[^>]*type="text"/);
});

test("explicit int_props metadata preserves Int64 versus numeric-looking strings", () => {
  assert.match(protocol, /fields\["int_props"\] = Json::array\(int_prop_names\(node\.props\)\.map\(Json::string\)\)/);
  assert.match(protocol, /fields\["int_list_props"\] = Json::array\(int_list_prop_names\(node\.props\)\.map\(Json::string\)\)/);
  assert.match(protocol, /fields\["int_list_indices"\] = int_list_indices\(node\.props\)/);
  assert.match(importer, /fn restore_int_path/);
  assert.match(importer, /int_list_indices\(/);
  assert.match(importer, /if !integer_strings \{ return @core\.Str\(value\) \}/);
  assert.match(importer, /parsed\.to_string\(\) != value/);
  assert.match(importer, /int_names\.contains\(entry\.0\) \|\| int_list_names\.contains\(entry\.0\)/);
  assert.match(importer, /Number\(value, \.\.\) => @core\.Float\(value\)/);
  assert.doesNotMatch(importer, /integer\.to_double\(\) == value[\s\S]*?@core\.Int\(integer\)/);
});

test("browser graph round-trip preserves IDs above 2^53 as strings", () => {
  const graph = {
    nodes: [{ id: "9007199254740993", labels: ["N"], props: { external: "9007199254740995" } }],
    edges: [{ id: "9007199254740997", from: "9007199254740993", to: "9007199254740993", kind: "E", props: {} }],
  };
  const normalized = normalizeGraphIds(JSON.parse(JSON.stringify(graph)));
  assert.equal(normalized.nodes[0].id, "9007199254740993");
  assert.equal(normalized.edges[0].from, "9007199254740993");
  assert.equal(normalized.nodes[0].props.external, "9007199254740995");
  assert.deepEqual(JSON.parse(JSON.stringify(normalized)), graph);
  assert.ok(createLayout(normalized.nodes, 900, 520).has("9007199254740993"));
});

test("browser algorithm arguments and highlights keep large IDs lossless", () => {
  const args = algorithmArguments({ name: "shortest", start: "9007199254740993", goal: "9007199254740995" });
  assert.deepEqual(args, { start: "9007199254740993", goal: "9007199254740995" });
  assert.deepEqual(JSON.parse(JSON.stringify(args)), args);
  const highlight = highlightForRow({
    row_highlights: [{ node_ids: ["9007199254740993"], edge_ids: ["9007199254740997"] }],
  }, 0);
  assert.deepEqual(highlight, { node_ids: ["9007199254740993"], edge_ids: ["9007199254740997"] });
  assert.throws(() => normalizeGraphIds({ nodes: [{ id: 9007199254740992 }], edges: [] }), /safe integer|decimal string/i);
});

console.log(`${passed} passed, 0 failed`);
