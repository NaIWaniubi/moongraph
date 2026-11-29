import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { graphEmptyHidden } from "../web/ui-core.mjs";

const css = await readFile(new URL("../web/styles.css", import.meta.url), "utf8");
const app = await readFile(new URL("../web/app.mjs", import.meta.url), "utf8");

let passed = 0;
function test(name, body) {
  body();
  passed += 1;
  console.log(`ok ${passed} - ${name}`);
}

test("empty state is visible only when the graph has no nodes", () => {
  assert.equal(graphEmptyHidden(null), false);
  assert.equal(graphEmptyHidden({ nodes: [] }), false);
  assert.equal(graphEmptyHidden({ nodes: [{ id: "1" }] }), true);
});

test("graph-empty hidden rule overrides display grid", () => {
  const rule = css.match(/\.graph-empty\[hidden\]\s*\{([^}]*)\}/);
  assert.ok(rule, "missing .graph-empty[hidden] rule");
  assert.match(rule[1], /display\s*:\s*none\s*!important/);
  assert.match(app, /ui\.graphEmpty\.hidden = graphEmptyHidden\(state\.graph\)/);
});

console.log(`${passed} passed, 0 failed`);
