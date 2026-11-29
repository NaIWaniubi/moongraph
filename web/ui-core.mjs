const MIN_ZOOM = 0.35;
const MAX_ZOOM = 3.5;

export function clampZoom(value) {
  if (!Number.isFinite(value)) return 1;
  return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, value));
}

export function nodeLabel(node) {
  return String(node?.props?.title ?? node?.props?.name ?? node?.id ?? "");
}

export function graphEmptyHidden(graph) {
  return (graph?.nodes?.length ?? 0) > 0;
}

export function createLayout(nodes, width, height) {
  const layout = new Map();
  const count = nodes.length;
  if (count === 0) return layout;
  const centerX = width / 2;
  const centerY = height / 2;
  const padding = 56;
  const radiusX = Math.max(40, width / 2 - padding);
  const radiusY = Math.max(40, height / 2 - padding);
  const goldenAngle = Math.PI * (3 - Math.sqrt(5));

  nodes.forEach((node, index) => {
    let x;
    let y;
    if (count === 1) {
      x = centerX;
      y = centerY;
    } else if (count <= 8) {
      const angle = (index / count) * Math.PI * 2 - Math.PI / 2;
      x = centerX + Math.cos(angle) * radiusX;
      y = centerY + Math.sin(angle) * radiusY;
    } else {
      const angle = index * goldenAngle - Math.PI / 2;
      const radius = Math.sqrt((index + 0.5) / count);
      x = centerX + Math.cos(angle) * radiusX * radius;
      y = centerY + Math.sin(angle) * radiusY * radius;
    }
    layout.set(String(node.id), { x, y });
  });

  return layout;
}

export function normalizeId(value) {
  if (typeof value === "string" && /^-?(0|[1-9]\d*)$/.test(value)) {
    const parsed = BigInt(value);
    if (parsed < -(1n << 63n) || parsed > (1n << 63n) - 1n) {
      throw new Error("ID must be an Int64 decimal string");
    }
    return value;
  }
  if (typeof value === "bigint") {
    if (value < -(1n << 63n) || value > (1n << 63n) - 1n) {
      throw new Error("ID must be an Int64 decimal string");
    }
    return value.toString();
  }
  if (typeof value === "number" && Number.isSafeInteger(value)) return String(value);
  throw new Error("ID must be a safe integer or an Int64 decimal string");
}

export function normalizeGraphIds(graph) {
  return {
    ...graph,
    nodes: (graph?.nodes ?? []).map((node) => ({ ...node, id: normalizeId(node.id) })),
    edges: (graph?.edges ?? []).map((edge) => ({
      ...edge,
      id: normalizeId(edge.id),
      from: normalizeId(edge.from),
      to: normalizeId(edge.to),
    })),
  };
}

function normalizeHighlight(highlight) {
  return {
    node_ids: (highlight?.node_ids ?? []).map(normalizeId),
    edge_ids: (highlight?.edge_ids ?? []).map(normalizeId),
  };
}

export function highlightForRow(result, index) {
  const row = result?.row_highlights?.[index];
  if (row && Array.isArray(row.node_ids) && Array.isArray(row.edge_ids)) return normalizeHighlight(row);
  const all = result?.highlight;
  if (all && Array.isArray(all.node_ids) && Array.isArray(all.edge_ids)) return normalizeHighlight(all);
  return { node_ids: [], edge_ids: [] };
}

export function algorithmArguments({ name, start, goal, iterations, damping }) {
  if (name === "pagerank") return { iterations: Number(iterations), damping: Number(damping) };
  if (name === "bfs" || name === "dfs") return { start: normalizeId(start) };
  if (name === "shortest") return { start: normalizeId(start), goal: normalizeId(goal) };
  return {};
}

export function formatValue(value) {
  if (value === null || value === undefined) return "null";
  if (typeof value === "string") return value;
  if (typeof value === "number" || typeof value === "boolean") return String(value);
  if (Array.isArray(value)) return `[${value.map(formatValue).join(", ")}]`;
  try {
    return JSON.stringify(value);
  } catch {
    return String(value);
  }
}
