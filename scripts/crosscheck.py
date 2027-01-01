#!/usr/bin/env python3

"""MoonGraph cross-check against NetworkX and golden Cypher results."""
from __future__ import annotations

import sys as _sys
try:
    _sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    _sys.stderr.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

import json
import random
import subprocess
import tempfile
from pathlib import Path

import networkx as nx

ROOT = Path(__file__).resolve().parents[1]

def _native_bin() -> Path:
    base = ROOT / "_build/native/release/build/cmd/main"
    exe = base / "main.exe"
    return exe if exe.exists() else base / "main"
CLI = _native_bin()


def run(*args: str, ok: tuple[int, ...] = (0,)) -> subprocess.CompletedProcess[str]:
    result = subprocess.run([str(CLI), *args], cwd=ROOT, text=True, capture_output=True, timeout=60)
    if result.returncode not in ok:
        raise AssertionError(f"command {args!r} exited {result.returncode}\nstdout={result.stdout}\nstderr={result.stderr}")
    return result


def write_csv(tmp: Path) -> Path:
    nodes = tmp / "nodes.csv"
    edges = tmp / "edges.csv"
    node_lines = ["id,labels,props"]
    for i in range(1, 6):
        node_lines.append(f'{i},N,"{{""i"":{i}}}"')
    node_lines[0] = "id,labels,props"
    nodes.write_text("\n".join(node_lines) + "\n", encoding="utf-8")
    edge_rows = [(1, 2), (1, 3), (2, 3), (3, 4)]
    edge_lines = ["id,from,to,kind,props"]
    for i, (source, target) in enumerate(edge_rows, 1):
        edge_lines.append(f'{i},{source},{target},E,"{{}}"')
    edges.write_text("\n".join(edge_lines) + "\n", encoding="utf-8")
    return tmp / "db"


def import_graph(tmp: Path) -> Path:
    db = write_csv(tmp)
    run("import", "--db", str(db), "--format", "csv", "--nodes", str(tmp / "nodes.csv"), "--edges", str(tmp / "edges.csv"))
    return db


def algorithm_crosscheck(tmp: Path) -> None:
    db = import_graph(tmp)
    graph = nx.DiGraph()
    graph.add_nodes_from(range(1, 6))
    graph.add_edges_from([(1, 2), (1, 3), (2, 3), (3, 4)])

    bfs = [int(value) for value in json.loads(run("algo", "--db", str(db), "--name", "bfs", "--start", "1").stdout)["order"]]
    assert bfs == list(nx.bfs_tree(graph, 1).nodes()), (bfs, list(nx.bfs_tree(graph, 1).nodes()))

    dfs = [int(value) for value in json.loads(run("algo", "--db", str(db), "--name", "dfs", "--start", "1").stdout)["order"]]
    assert dfs == list(nx.dfs_preorder_nodes(graph, 1)), (dfs, list(nx.dfs_preorder_nodes(graph, 1)))

    shortest = [int(value) for value in json.loads(run("algo", "--db", str(db), "--name", "shortest", "--start", "1", "--goal", "4").stdout)["path"]]
    assert shortest == nx.shortest_path(graph, 1, 4), shortest

    components = [[int(value) for value in component] for component in json.loads(run("algo", "--db", str(db), "--name", "components").stdout)["components"]]
    expected_components = sorted([sorted(component) for component in nx.weakly_connected_components(graph)])
    assert sorted(components) == expected_components, (components, expected_components)

    ranks = json.loads(run("algo", "--db", str(db), "--name", "pagerank", "--iterations", "100").stdout)["ranks"]
    actual = {int(item["id"]): item["rank"] for item in ranks}
    expected = nx.pagerank(graph, alpha=0.85, max_iter=100, tol=1e-12)
    for node in graph:
        assert abs(actual[node] - expected[node]) < 1e-9, (node, actual[node], expected[node])


def cypher_crosscheck(tmp: Path) -> None:
    db = tmp / "cypher-db"
    run("import", "--db", str(db), "--format", "csv", "--nodes", str(ROOT / "fixtures/nodes.csv"), "--edges", str(ROOT / "fixtures/edges.csv"))
    query = "MATCH (u:User)-[r:RATED]->(m:Movie) WHERE r.rating >= 4 RETURN m.title AS title, r.rating AS rating ORDER BY title ASC"
    result = json.loads(run("query", "--db", str(db), "--query", query).stdout)
    assert result["columns"] == ["title", "rating"]
    assert result["rows"] == [["Inception", 4], ["Matrix", 5]], result
    aggregate = json.loads(run("query", "--db", str(db), "--query", "MATCH (u:User)-[r:RATED]->(m:Movie) RETURN u.name AS name, avg(r.rating) AS score ORDER BY score DESC").stdout)
    assert aggregate["rows"] == [["Alice", 4.5], ["Bob", 3.0]], aggregate
    plan = json.loads(run("query", "--db", str(db), "--query", "MATCH (u:User {name: 'Alice'}) RETURN u", "--explain").stdout)
    assert plan["index_used"] is True and plan["estimated_rows"] == 1, plan


def wal_and_mutation(tmp: Path) -> None:
    db = import_graph(tmp)
    wal = db / "wal.bin"
    original = wal.read_bytes()
    wal.write_bytes(original + b"\x01")
    recovery = json.loads(run("wal", "--db", str(db)).stdout)
    assert recovery["stop"] == "truncated", recovery
    assert recovery["valid_bytes"] == len(original), recovery
    wal.write_bytes(original)

    rng = random.Random(7540)
    alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789()[]:,.=<>*+-|"
    for _ in range(100):
        query = "MATCH " + "".join(rng.choice(alphabet) for _ in range(rng.randrange(0, 40)))
        run("query", "--db", str(db), "--query", query, ok=(0, 2))


def main() -> None:
    if not CLI.exists():
        raise SystemExit("native CLI not found; run moon build --target native --release cmd/main")
    with tempfile.TemporaryDirectory(prefix="moongraph-crosscheck-") as directory:
        tmp = Path(directory)
        checks = [
            ("networkx-algorithms", lambda: algorithm_crosscheck(tmp)),
            ("cypher-golden", lambda: cypher_crosscheck(tmp)),
            ("wal-and-mutation", lambda: wal_and_mutation(tmp)),
        ]
        for name, check in checks:
            check()
            print(f"PASS {name}")
    print("moongraph crosscheck: 3/3 groups passed")


if __name__ == "__main__":
    main()
