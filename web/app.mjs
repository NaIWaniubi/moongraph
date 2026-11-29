import { createRuntime } from "./runtime.js";
import { clampZoom, createLayout, formatValue, highlightForRow, nodeLabel } from "./ui-core.mjs";

const SVG_NS = "http://www.w3.org/2000/svg";
const VIEW_WIDTH = 900;
const VIEW_HEIGHT = 520;

const presets = {
  movies: `MATCH (u:User)-[r:RATED]->(m:Movie)
WHERE r.rating >= 4
RETURN id(u) AS user_node_id,
       id(r) AS edge_id,
       id(m) AS movie_node_id,
       m.title AS title,
       r.rating AS rating
ORDER BY title ASC`,
  users: `MATCH (u:User)-[:KNOWS]->(v:User)
RETURN id(u) AS from_node_id,
       id(v) AS to_node_id,
       u.name AS from_name,
       v.name AS to_name
ORDER BY from_name ASC`,
  path: `MATCH (u:User {name: 'Alice'})-[:RATED*1..2]->(m:Movie)
RETURN id(u) AS user_node_id,
       id(m) AS movie_node_id,
       m.title AS title
ORDER BY title ASC`,
};

const userFixture = {
  nodes: [
    { id: 1, labels: ["User"], props: { name: "Alice", age: 30 } },
    { id: 2, labels: ["User"], props: { name: "Bob", age: 25 } },
    { id: 3, labels: ["User"], props: { name: "Carol", age: 35 } },
    { id: 4, labels: ["User"], props: { name: "Dave", age: 28 } },
  ],
  edges: [
    { id: 1, from: 1, to: 2, kind: "KNOWS", props: { since: 2020 } },
    { id: 2, from: 2, to: 3, kind: "KNOWS", props: { since: 2021 } },
    { id: 3, from: 3, to: 4, kind: "KNOWS", props: { since: 2022 } },
    { id: 4, from: 1, to: 3, kind: "KNOWS", props: { since: 2023 } },
  ],
};

const state = {
  runtime: null,
  graph: null,
  positions: new Map(),
  nodeElements: new Map(),
  edgeElements: new Map(),
  selectedNodeId: null,
  highlight: { node_ids: [], edge_ids: [] },
  zoom: 1,
  source: "—",
  queryResult: null,
  dragging: null,
};

const el = (id) => document.getElementById(id);
const ui = {
  coreStatus: el("coreStatus"),
  coreStatusText: el("coreStatusText"),
  loadSampleTop: el("loadSampleTop"),
  fixtureMovies: el("fixtureMovies"),
  fixtureUsers: el("fixtureUsers"),
  dropzone: el("dropzone"),
  nodesFile: el("nodesFile"),
  edgesFile: el("edgesFile"),
  nodesFileName: el("nodesFileName"),
  edgesFileName: el("edgesFileName"),
  importCsv: el("importCsv"),
  importWarnings: el("importWarnings"),
  statNodes: el("statNodes"),
  statEdges: el("statEdges"),
  statLabels: el("statLabels"),
  graphSvg: el("graphSvg"),
  graphViewport: el("graphViewport"),
  graphEmpty: el("graphEmpty"),
  graphRootLabel: el("graphRootLabel"),
  zoomOut: el("zoomOut"),
  zoomReset: el("zoomReset"),
  zoomIn: el("zoomIn"),
  inspectorTitle: el("inspectorTitle"),
  inspectorBadge: el("inspectorBadge"),
  inspectorContent: el("inspectorContent"),
  cypherEditor: el("cypherEditor"),
  runQuery: el("runQuery"),
  queryError: el("queryError"),
  planStatus: el("planStatus"),
  planRows: el("planRows"),
  planIndex: el("planIndex"),
  planElapsed: el("planElapsed"),
  planSteps: el("planSteps"),
  resultsCount: el("resultsCount"),
  resultsWrap: el("resultsWrap"),
  resultsHead: el("resultsHead"),
  resultsBody: el("resultsBody"),
  resultsEmpty: el("resultsEmpty"),
  algoName: el("algoName"),
  algoStart: el("algoStart"),
  algoGoal: el("algoGoal"),
  algoIterations: el("algoIterations"),
  algoDamping: el("algoDamping"),
  runAlgo: el("runAlgo"),
  clearHighlight: el("clearHighlight"),
  algoError: el("algoError"),
  algoOutput: el("algoOutput"),
};

function setStatus(text, kind = "pending") {
  ui.coreStatusText.textContent = text;
  ui.coreStatus.dataset.kind = kind;
}

function setBusy(busy) {
  for (const button of [ui.loadSampleTop, ui.fixtureMovies, ui.fixtureUsers, ui.importCsv, ui.runQuery, ui.runAlgo]) {
    button.disabled = busy;
  }
}

function showError(box, message) {
  box.textContent = message;
  box.classList.add("visible");
}

function clearError(box) {
  box.textContent = "";
  box.classList.remove("visible");
}

function callProtocol(args) {
  if (!state.runtime) throw new Error("WASM 核心尚未就绪");
  const result = state.runtime.run(args);
  if (result.exitCode !== null && result.exitCode !== 0) {
    throw new Error(result.stderr || `WASM 退出码 ${result.exitCode}`);
  }
  try {
    return JSON.parse(result.stdout);
  } catch {
    throw new Error(`WASM 返回了非法 JSON：${result.stdout.slice(0, 200)}`);
  }
}

function svgElement(tag, attributes = {}) {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [name, value] of Object.entries(attributes)) node.setAttribute(name, String(value));
  return node;
}

function updateViewBox() {
  const width = VIEW_WIDTH / state.zoom;
  const height = VIEW_HEIGHT / state.zoom;
  const x = VIEW_WIDTH / 2 - width / 2;
  const y = VIEW_HEIGHT / 2 - height / 2;
  ui.graphSvg.setAttribute("viewBox", `${x} ${y} ${width} ${height}`);
}

function setZoom(value) {
  state.zoom = clampZoom(value);
  updateViewBox();
}

function clientToWorld(event) {
  const point = ui.graphSvg.createSVGPoint();
  point.x = event.clientX;
  point.y = event.clientY;
  const matrix = ui.graphSvg.getScreenCTM();
  if (!matrix) return { x: 0, y: 0 };
  const transformed = point.matrixTransform(matrix.inverse());
  return { x: transformed.x, y: transformed.y };
}

function updateGraphPositions() {
  for (const [id, element] of state.nodeElements) {
    const position = state.positions.get(String(id));
    if (position) element.setAttribute("transform", `translate(${position.x} ${position.y})`);
  }
  for (const [id, element] of state.edgeElements) {
    const edge = state.graph?.edges.find((item) => String(item.id) === String(id));
    if (!edge) continue;
    const from = state.positions.get(String(edge.from));
    const to = state.positions.get(String(edge.to));
    if (!from || !to) continue;
    element.setAttribute("x1", from.x);
    element.setAttribute("y1", from.y);
    element.setAttribute("x2", to.x);
    element.setAttribute("y2", to.y);
  }
}

function applyHighlight(highlight = { node_ids: [], edge_ids: [] }) {
  state.highlight = {
    node_ids: Array.isArray(highlight.node_ids) ? highlight.node_ids.map(String) : [],
    edge_ids: Array.isArray(highlight.edge_ids) ? highlight.edge_ids.map(String) : [],
  };
  const hasNodes = state.highlight.node_ids.length > 0;
  const hasEdges = state.highlight.edge_ids.length > 0;
  const active = hasNodes || hasEdges;

  for (const [id, element] of state.nodeElements) {
    const highlighted = state.highlight.node_ids.includes(String(id));
    element.classList.toggle("is-highlighted", highlighted);
    element.classList.toggle("is-dimmed", active && !highlighted);
    element.classList.toggle("is-selected", String(id) === String(state.selectedNodeId));
  }
  for (const [id, element] of state.edgeElements) {
    const highlighted = state.highlight.edge_ids.includes(String(id));
    element.classList.toggle("is-highlighted", highlighted);
    element.classList.toggle("is-dimmed", active && !highlighted);
    const marker = highlighted ? "arrowHeadActive" : "arrowHead";
    element.setAttribute("marker-end", `url(#${marker})`);
  }
}

function selectNode(id) {
  state.selectedNodeId = id === null ? null : String(id);
  applyHighlight(state.highlight);
  renderInspector();
}

function renderInspector() {
  const node = state.graph?.nodes.find((item) => String(item.id) === String(state.selectedNodeId));
  if (!node) {
    ui.inspectorTitle.textContent = "节点检查器";
    ui.inspectorBadge.textContent = "等待选择";
    ui.inspectorContent.textContent = "点击图中的节点查看属性；拖动节点调整布局，滚轮或按钮缩放。";
    ui.inspectorContent.className = "muted small";
    return;
  }
  ui.inspectorTitle.textContent = nodeLabel(node);
  ui.inspectorBadge.textContent = `节点 #${node.id}`;
  ui.inspectorContent.className = "";
  ui.inspectorContent.replaceChildren();

  const list = document.createElement("dl");
  list.className = "inspector-grid";
  const rows = [
    ["ID", String(node.id)],
    ["标签", (node.labels ?? []).join(" / ") || "—"],
    ...Object.entries(node.props ?? {}).map(([key, value]) => [key, formatValue(value)]),
  ];
  for (const [key, value] of rows) {
    const dt = document.createElement("dt");
    dt.textContent = key;
    const dd = document.createElement("dd");
    dd.textContent = value;
    list.append(dt, dd);
  }
  ui.inspectorContent.append(list);
}

function renderGraph() {
  state.nodeElements.clear();
  state.edgeElements.clear();
  ui.graphViewport.replaceChildren();
  ui.graphEmpty.hidden = Boolean(state.graph?.nodes.length);

  if (!state.graph) return;
  for (const edge of state.graph.edges) {
    const from = state.positions.get(String(edge.from));
    const to = state.positions.get(String(edge.to));
    if (!from || !to) continue;
    const line = svgElement("line", {
      class: "graph-edge",
      x1: from.x,
      y1: from.y,
      x2: to.x,
      y2: to.y,
      "marker-end": "url(#arrowHead)",
    });
    const title = svgElement("title");
    title.textContent = `${edge.kind} #${edge.id}: ${edge.from} → ${edge.to}`;
    line.append(title);
    ui.graphViewport.append(line);
    state.edgeElements.set(String(edge.id), line);
  }

  for (const node of state.graph.nodes) {
    const position = state.positions.get(String(node.id));
    if (!position) continue;
    const group = svgElement("g", {
      class: "graph-node",
      transform: `translate(${position.x} ${position.y})`,
      "data-id": node.id,
      "data-label": node.labels?.[0] ?? "Other",
      tabindex: "0",
      role: "button",
      "aria-label": `节点 ${node.id}，${nodeLabel(node)}，标签 ${(node.labels ?? []).join("、") || "无"}`,
    });
    const title = svgElement("title");
    title.textContent = `${nodeLabel(node)} · #${node.id}`;
    const circle = svgElement("circle", { class: "node-circle", r: 30 });
    const text = svgElement("text", { class: "node-text", y: -2 });
    const label = nodeLabel(node);
    text.textContent = label.length > 14 ? `${label.slice(0, 13)}…` : label;
    const subtext = svgElement("text", { class: "node-subtext", y: 15 });
    subtext.textContent = (node.labels ?? []).join(" · ") || `#${node.id}`;
    group.append(title, circle, text, subtext);

    group.addEventListener("pointerdown", (event) => {
      if (event.button !== 0) return;
      event.preventDefault();
      group.focus({ preventScroll: true });
      const world = clientToWorld(event);
      const origin = state.positions.get(String(node.id));
      state.dragging = {
        id: String(node.id),
        pointerId: event.pointerId,
        startX: world.x,
        startY: world.y,
        originX: origin.x,
        originY: origin.y,
        moved: false,
      };
      group.setPointerCapture(event.pointerId);
    });
    group.addEventListener("pointermove", (event) => {
      const drag = state.dragging;
      if (!drag || drag.id !== String(node.id) || drag.pointerId !== event.pointerId) return;
      const world = clientToWorld(event);
      const dx = world.x - drag.startX;
      const dy = world.y - drag.startY;
      if (Math.abs(dx) + Math.abs(dy) > 3) drag.moved = true;
      const next = state.positions.get(String(node.id));
      next.x = drag.originX + dx;
      next.y = drag.originY + dy;
      updateGraphPositions();
    });
    const finishDrag = (event) => {
      const drag = state.dragging;
      if (!drag || drag.id !== String(node.id) || drag.pointerId !== event.pointerId) return;
      if (group.hasPointerCapture(event.pointerId)) group.releasePointerCapture(event.pointerId);
      state.dragging = null;
      if (!drag.moved) selectNode(String(node.id));
    };
    group.addEventListener("pointerup", finishDrag);
    group.addEventListener("pointercancel", finishDrag);
    group.addEventListener("keydown", (event) => {
      if (event.key === "Enter" || event.key === " ") {
        event.preventDefault();
        selectNode(String(node.id));
      }
    });

    ui.graphViewport.append(group);
    state.nodeElements.set(String(node.id), group);
  }
  applyHighlight(state.highlight);
}

function updateStats() {
  const nodes = state.graph?.nodes ?? [];
  const edges = state.graph?.edges ?? [];
  const labels = new Set(nodes.flatMap((node) => node.labels ?? []));
  ui.statNodes.textContent = String(nodes.length);
  ui.statEdges.textContent = String(edges.length);
  ui.statLabels.textContent = String(labels.size);
  ui.graphRootLabel.textContent = `source: ${state.source}`;
}

function loadGraph(graph, source) {
  state.graph = graph;
  state.source = source;
  state.positions = createLayout(graph.nodes ?? [], VIEW_WIDTH, VIEW_HEIGHT);
  state.selectedNodeId = null;
  state.highlight = { node_ids: [], edge_ids: [] };
  state.queryResult = null;
  setZoom(1);
  updateStats();
  renderGraph();
  renderInspector();
}

function renderPlan(plan, elapsedUs) {
  ui.planStatus.textContent = "QueryPlan 已生成";
  ui.planRows.textContent = String(plan?.estimated_rows ?? "—");
  ui.planIndex.textContent = plan?.index_used ? "已使用" : "全扫描";
  ui.planElapsed.textContent = Number.isFinite(elapsedUs) ? `${elapsedUs} µs` : "—";
  ui.planSteps.replaceChildren();
  const steps = plan?.steps ?? [];
  if (steps.length === 0) {
    const item = document.createElement("li");
    item.textContent = "计划没有步骤";
    ui.planSteps.append(item);
    return;
  }
  for (const step of steps) {
    const item = document.createElement("li");
    item.textContent = step;
    ui.planSteps.append(item);
  }
}

function renderResults(result) {
  state.queryResult = result;
  const columns = result.columns ?? [];
  const rows = result.rows ?? [];
  ui.resultsCount.textContent = `${rows.length} 行`;
  ui.resultsHead.replaceChildren();
  ui.resultsBody.replaceChildren();

  const headerRow = document.createElement("tr");
  for (const column of columns) {
    const th = document.createElement("th");
    th.scope = "col";
    th.textContent = column;
    headerRow.append(th);
  }
  const actionTh = document.createElement("th");
  actionTh.scope = "col";
  actionTh.textContent = "操作";
  headerRow.append(actionTh);
  ui.resultsHead.append(headerRow);

  if (rows.length === 0) {
    ui.resultsWrap.hidden = true;
    ui.resultsEmpty.hidden = false;
    ui.resultsEmpty.textContent = "查询完成，没有匹配行。";
    return;
  }

  ui.resultsEmpty.hidden = true;
  ui.resultsWrap.hidden = false;
  rows.forEach((row, index) => {
    const tr = document.createElement("tr");
    row.forEach((value) => {
      const td = document.createElement("td");
      td.textContent = formatValue(value);
      tr.append(td);
    });
    const actionTd = document.createElement("td");
    const button = document.createElement("button");
    button.type = "button";
    button.className = "row-locate";
    button.textContent = "定位";
    button.setAttribute("aria-label", `在图中高亮第 ${index + 1} 行结果`);
    button.addEventListener("click", () => {
      applyHighlight(highlightForRow(result, index));
      for (const rowElement of ui.resultsBody.children) rowElement.classList.remove("is-active");
      tr.classList.add("is-active");
      const highlight = highlightForRow(result, index);
      if (highlight.node_ids.length > 0) selectNode(highlight.node_ids[0]);
    });
    actionTd.append(button);
    tr.append(actionTd);
    ui.resultsBody.append(tr);
  });
}

async function runQuery() {
  if (!state.graph) {
    showError(ui.queryError, "请先载入示例或导入 CSV。");
    return;
  }
  clearError(ui.queryError);
  ui.runQuery.disabled = true;
  ui.runQuery.textContent = "执行中…";
  try {
    const result = callProtocol(["moongraph-web-v2", "query", JSON.stringify(state.graph), ui.cypherEditor.value]);
    if (result.error) throw new Error(result.error);
    renderPlan(result.plan, result.elapsed_us);
    renderResults(result);
    applyHighlight(result.highlight);
    setStatus(`查询完成 · ${result.rows?.length ?? 0} 行 · ${result.elapsed_us ?? 0} µs`, "success");
  } catch (error) {
    showError(ui.queryError, error.message);
    setStatus("查询失败", "error");
  } finally {
    ui.runQuery.disabled = false;
    ui.runQuery.textContent = "执行查询";
  }
}

function algoArguments() {
  const name = ui.algoName.value;
  if (name === "pagerank") {
    return {
      iterations: Number(ui.algoIterations.value),
      damping: Number(ui.algoDamping.value),
    };
  }
  if (name === "bfs" || name === "dfs") return { start: Number(ui.algoStart.value) };
  if (name === "shortest") return { start: Number(ui.algoStart.value), goal: Number(ui.algoGoal.value) };
  return {};
}

function updateAlgoFields() {
  const name = ui.algoName.value;
  ui.algoStart.disabled = name === "pagerank" || name === "components";
  ui.algoGoal.disabled = name !== "shortest";
  ui.algoIterations.disabled = name !== "pagerank";
  ui.algoDamping.disabled = name !== "pagerank";
}

function runAlgo() {
  if (!state.graph) {
    showError(ui.algoError, "请先载入示例或导入 CSV。");
    return;
  }
  clearError(ui.algoError);
  ui.runAlgo.disabled = true;
  try {
    const name = ui.algoName.value;
    const result = callProtocol(["moongraph-web-v2", "algo", JSON.stringify(state.graph), name, JSON.stringify(algoArguments())]);
    if (result.error) throw new Error(result.error);
    ui.algoOutput.hidden = false;
    ui.algoOutput.textContent = JSON.stringify(result.result, null, 2);
    applyHighlight(result.highlight);
    setStatus(`${name} 完成 · ${result.elapsed_us ?? 0} µs`, "success");
  } catch (error) {
    showError(ui.algoError, error.message);
    setStatus("算法失败", "error");
  } finally {
    ui.runAlgo.disabled = false;
  }
}

async function loadMovies() {
  const graph = callProtocol(["moongraph-web-v2", "graph"]);
  if (graph.error) throw new Error(graph.error);
  loadGraph(graph, "电影评分示例");
  ui.fixtureMovies.classList.add("active");
  ui.fixtureUsers.classList.remove("active");
  setPreset("movies", false);
  setStatus("电影示例已载入 · 4 节点 / 3 关系", "success");
}

async function loadUsers() {
  const graph = callProtocol(["moongraph-web-v2", "import-json", JSON.stringify(userFixture)]);
  if (graph.error) throw new Error(graph.error);
  if (graph.errors?.length) throw new Error(graph.errors.join("; "));
  loadGraph(graph, "用户关注 JSON 示例");
  ui.fixtureUsers.classList.add("active");
  ui.fixtureMovies.classList.remove("active");
  setPreset("users", false);
  setStatus("用户示例已载入 · 4 节点 / 4 关系", "success");
}

function setPreset(name, execute = true) {
  ui.cypherEditor.value = presets[name] ?? presets.movies;
  for (const button of document.querySelectorAll("[data-preset]")) {
    button.classList.toggle("active", button.dataset.preset === name);
  }
  clearError(ui.queryError);
  if (execute && state.runtime && state.graph) void runQuery();
}

function updateFileLabel(input, label, fileName) {
  label.textContent = fileName || "未选择";
  label.title = fileName || "";
}

async function importCsv() {
  const nodesFile = ui.nodesFile.files[0];
  const edgesFile = ui.edgesFile.files[0];
  if (!nodesFile || !edgesFile) {
    showError(ui.queryError, "请同时选择节点 CSV 和关系 CSV 文件。");
    return;
  }
  clearError(ui.queryError);
  ui.importWarnings.hidden = true;
  ui.importCsv.disabled = true;
  ui.importCsv.textContent = "解析中…";
  try {
    const [nodesText, edgesText] = await Promise.all([nodesFile.text(), edgesFile.text()]);
    const graph = callProtocol(["moongraph-web-v2", "import-csv", nodesText, edgesText]);
    if (graph.error) throw new Error(graph.error);
    if (graph.errors?.length) {
      ui.importWarnings.replaceChildren();
      const title = document.createElement("strong");
      title.textContent = `导入完成，但有 ${graph.errors.length} 条错误`;
      const list = document.createElement("ul");
      for (const message of graph.errors) {
        const item = document.createElement("li");
        item.textContent = message;
        list.append(item);
      }
      ui.importWarnings.append(title, list);
      ui.importWarnings.hidden = false;
    }
    if ((graph.nodes?.length ?? 0) === 0 && (graph.errors?.length ?? 0) > 0) {
      throw new Error("没有可用的节点，未替换当前图。");
    }
    loadGraph(graph, nodesFile.name);
    ui.fixtureMovies.classList.remove("active");
    ui.fixtureUsers.classList.remove("active");
    setStatus(`CSV 导入完成 · ${graph.counts?.nodes ?? 0} 节点 / ${graph.counts?.edges ?? 0} 关系`, graph.errors?.length ? "pending" : "success");
  } catch (error) {
    showError(ui.queryError, error.message);
    setStatus("CSV 导入失败", "error");
  } finally {
    ui.importCsv.disabled = false;
    ui.importCsv.textContent = "解析 CSV 并构建图";
  }
}

function assignDroppedFiles(files) {
  const list = Array.from(files);
  if (list.length < 2) return false;
  const nodes = list.find((file) => /node/i.test(file.name)) ?? list[0];
  const edges = list.find((file) => /edge/i.test(file.name)) ?? list.find((file) => file !== nodes);
  if (!nodes || !edges) return false;
  const nodesTransfer = new DataTransfer();
  const edgesTransfer = new DataTransfer();
  nodesTransfer.items.add(nodes);
  edgesTransfer.items.add(edges);
  ui.nodesFile.files = nodesTransfer.files;
  ui.edgesFile.files = edgesTransfer.files;
  updateFileLabel(ui.nodesFile, ui.nodesFileName, nodes.name);
  updateFileLabel(ui.edgesFile, ui.edgesFileName, edges.name);
  return true;
}

function bindEvents() {
  ui.loadSampleTop.addEventListener("click", () => loadMovies().catch((error) => {
    showError(ui.queryError, error.message);
    setStatus("示例载入失败", "error");
  }));
  ui.fixtureMovies.addEventListener("click", () => loadMovies().catch((error) => {
    showError(ui.queryError, error.message);
    setStatus("示例载入失败", "error");
  }));
  ui.fixtureUsers.addEventListener("click", () => loadUsers().catch((error) => {
    showError(ui.queryError, error.message);
    setStatus("示例载入失败", "error");
  }));
  ui.importCsv.addEventListener("click", importCsv);
  ui.nodesFile.addEventListener("change", () => updateFileLabel(ui.nodesFile, ui.nodesFileName, ui.nodesFile.files[0]?.name));
  ui.edgesFile.addEventListener("change", () => updateFileLabel(ui.edgesFile, ui.edgesFileName, ui.edgesFile.files[0]?.name));
  ui.dropzone.addEventListener("click", () => ui.nodesFile.click());
  ui.dropzone.addEventListener("keydown", (event) => {
    if (event.key === "Enter" || event.key === " ") {
      event.preventDefault();
      ui.nodesFile.click();
    }
  });
  for (const eventName of ["dragenter", "dragover"]) {
    ui.dropzone.addEventListener(eventName, (event) => {
      event.preventDefault();
      ui.dropzone.classList.add("dragging");
    });
  }
  for (const eventName of ["dragleave", "drop"]) {
    ui.dropzone.addEventListener(eventName, (event) => {
      event.preventDefault();
      ui.dropzone.classList.remove("dragging");
    });
  }
  ui.dropzone.addEventListener("drop", (event) => {
    if (!assignDroppedFiles(event.dataTransfer.files)) {
      showError(ui.queryError, "请一次拖入节点 CSV 和关系 CSV 两个文件。");
    }
  });

  ui.runQuery.addEventListener("click", runQuery);
  ui.cypherEditor.addEventListener("keydown", (event) => {
    if ((event.ctrlKey || event.metaKey) && event.key === "Enter") {
      event.preventDefault();
      void runQuery();
    }
  });
  for (const button of document.querySelectorAll("[data-preset]")) {
    button.addEventListener("click", () => setPreset(button.dataset.preset));
  }

  ui.zoomIn.addEventListener("click", () => setZoom(state.zoom * 1.2));
  ui.zoomOut.addEventListener("click", () => setZoom(state.zoom / 1.2));
  ui.zoomReset.addEventListener("click", () => setZoom(1));
  ui.graphSvg.addEventListener("wheel", (event) => {
    event.preventDefault();
    setZoom(state.zoom * (event.deltaY < 0 ? 1.12 : 1 / 1.12));
  }, { passive: false });

  ui.algoName.addEventListener("change", updateAlgoFields);
  ui.runAlgo.addEventListener("click", runAlgo);
  ui.clearHighlight.addEventListener("click", () => {
    applyHighlight({ node_ids: [], edge_ids: [] });
    for (const row of ui.resultsBody.children) row.classList.remove("is-active");
  });
  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape") {
      applyHighlight({ node_ids: [], edge_ids: [] });
      selectNode(null);
    }
  });
}

async function bootstrap() {
  bindEvents();
  updateAlgoFields();
  updateViewBox();
  setBusy(true);
  try {
    const response = await fetch("./main.wasm", { cache: "no-store" });
    if (!response.ok) throw new Error(`无法读取 main.wasm（HTTP ${response.status}）`);
    const module = await WebAssembly.compile(await response.arrayBuffer());
    state.runtime = createRuntime(module);
    await loadMovies();
    setBusy(false);
  } catch (error) {
    setStatus("WASM 核心不可用", "error");
    showError(ui.queryError, `${error.message}。请先在项目根目录运行 bash web/build.sh，然后重新加载页面。`);
    setBusy(false);
    for (const button of [ui.loadSampleTop, ui.fixtureMovies, ui.fixtureUsers, ui.importCsv, ui.runQuery, ui.runAlgo]) button.disabled = true;
  }
}

void bootstrap();
