const MIN_ZOOM = 0.35;
const MAX_ZOOM = 3.5;

export function clampZoom(value) {
  if (!Number.isFinite(value)) return 1;
  return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, value));
}

export function nodeLabel(node) {
  return String(node?.props?.title ?? node?.props?.name ?? node?.id ?? "");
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

export function highlightForRow(result, index) {
  const row = result?.row_highlights?.[index];
  if (row && Array.isArray(row.node_ids) && Array.isArray(row.edge_ids)) return row;
  const all = result?.highlight;
  if (all && Array.isArray(all.node_ids) && Array.isArray(all.edge_ids)) return all;
  return { node_ids: [], edge_ids: [] };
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
