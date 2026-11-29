import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const cypher = await readFile(new URL("../src/cypher/cypher.mbt", import.meta.url), "utf8");
const execute = await readFile(new URL("../src/cypher/execute.mbt", import.meta.url), "utf8");
const algo = await readFile(new URL("../src/algo/algo.mbt", import.meta.url), "utf8");

let passed = 0;
function test(name, body) {
  body();
  passed += 1;
  console.log(`ok ${passed} - ${name}`);
}

test("Cypher exposes configurable depth, expansion, result, and relationship budgets", () => {
  assert.match(cypher, /pub\(all\) struct ExecuteOptions/);
  for (const field of ["max_depth", "max_expansions", "max_results", "max_relationships"]) {
    assert.match(cypher, new RegExp(`\\b${field}\\s*:\\s*Int`));
  }
  assert.match(cypher, /DepthLimit\(Int\)/);
  assert.match(cypher, /Budget\(String\)/);
  assert.match(execute, /pub fn execute_with_options/);
});

test("variable path walker uses an explicit bounded stack rather than recursion", () => {
  assert.match(execute, /struct PathFrame/);
  assert.match(execute, /let stack : Array\[PathFrame\]/);
  assert.doesNotMatch(execute, /walk_paths\(graph, edge\.to/);
  assert.match(execute, /MAX_PATH_DEPTH|options\.max_depth/);
  assert.match(execute, /Budget\("expanded nodes"\)/);
  assert.match(execute, /Budget\("intermediate results"\)/);
  assert.match(execute, /Budget\("relationships"\)/);
});

test("safe LIMIT is applied while matching instead of only after projection", () => {
  assert.match(execute, /early_limit/);
  assert.match(execute, /Some\(value\) if output\.length\(\) >= value/);
  assert.match(execute, /Some\(value\) if next\.length\(\) >= value/);
});

test("graph DFS uses an explicit stack and exposes controlled limit errors", () => {
  assert.match(algo, /pub\(all\) suberror AlgorithmError/);
  assert.match(algo, /struct DfsFrame/);
  assert.match(algo, /pub fn dfs_with_limits/);
  assert.doesNotMatch(algo, /fn visit\(/);
  assert.match(algo, /AlgorithmError::DepthLimit|DepthLimit\(max_depth\)/);
  assert.match(algo, /AlgorithmError::ExpansionLimit|ExpansionLimit\(max_expansions\)/);
});

console.log(`${passed} passed, 0 failed`);
