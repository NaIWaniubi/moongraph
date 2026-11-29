import assert from "node:assert/strict";
import {
  clampZoom,
  createLayout,
  formatValue,
  highlightForRow,
  nodeLabel,
} from "../web/ui-core.mjs";

let passed = 0;
function test(name, body) {
  body();
  passed += 1;
  console.log(`ok ${passed} - ${name}`);
}

test("布局为每个节点生成稳定且位于画布边界内的坐标", () => {
  const nodes = [
    { id: 1, labels: ["User"], props: { name: "Alice" } },
    { id: 2, labels: ["User"], props: { name: "Bob" } },
    { id: 3, labels: ["Movie"], props: { title: "Matrix" } },
  ];
  const first = createLayout(nodes, 900, 520);
  const second = createLayout(nodes, 900, 520);
  assert.deepEqual(first, second);
  assert.equal(first.size, 3);
  for (const point of first.values()) {
    assert.ok(point.x >= 40 && point.x <= 860);
    assert.ok(point.y >= 40 && point.y <= 480);
  }
});

test("节点标签优先使用 title，其次 name，最后 id", () => {
  assert.equal(nodeLabel({ id: 3, props: { title: "Matrix", name: "ignored" } }), "Matrix");
  assert.equal(nodeLabel({ id: 1, props: { name: "Alice" } }), "Alice");
  assert.equal(nodeLabel({ id: 9, props: {} }), "9");
});

test("结果行高亮优先使用行级数据并回退到汇总高亮", () => {
  const result = {
    highlight: { node_ids: [1, 2], edge_ids: [3] },
    row_highlights: [
      { node_ids: [1], edge_ids: [] },
      { node_ids: [], edge_ids: [3] },
    ],
  };
  assert.deepEqual(highlightForRow(result, 0), { node_ids: ["1"], edge_ids: [] });
  assert.deepEqual(highlightForRow(result, 1), { node_ids: [], edge_ids: ["3"] });
  assert.deepEqual(highlightForRow(result, 99), { node_ids: ["1", "2"], edge_ids: ["3"] });
  assert.deepEqual(highlightForRow({}, 0), { node_ids: [], edge_ids: [] });
});

test("表格值格式化保留 null、布尔、数组与对象", () => {
  assert.equal(formatValue(null), "null");
  assert.equal(formatValue(true), "true");
  assert.equal(formatValue([1, "x"]), "[1, x]");
  assert.equal(formatValue({ name: "Alice" }), '{"name":"Alice"}');
  assert.equal(formatValue("Matrix"), "Matrix");
});

test("缩放范围被限制在可用区间", () => {
  assert.equal(clampZoom(0.01), 0.35);
  assert.equal(clampZoom(1.25), 1.25);
  assert.equal(clampZoom(99), 3.5);
});

console.log(`${passed} passed, 0 failed`);
