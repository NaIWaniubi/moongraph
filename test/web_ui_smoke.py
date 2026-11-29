from __future__ import annotations

import json
import time
from pathlib import Path

from playwright.sync_api import sync_playwright


ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "submission" / "evidence"
OUT.mkdir(parents=True, exist_ok=True)


def wait_for_text(page, selector: str, expected: str) -> str:
    deadline = time.monotonic() + 60
    text = ""
    while time.monotonic() < deadline:
        text = page.locator(selector).inner_text().strip()
        if expected in text:
            return text
        page.wait_for_timeout(100)
    raise AssertionError(f"{selector} did not contain {expected!r}; got {text!r}")


with sync_playwright() as p:
    browser = p.chromium.launch(headless=True)
    page = browser.new_page(viewport={"width": 1440, "height": 1000}, device_scale_factor=1)
    console_errors: list[str] = []
    page_errors: list[str] = []
    page.on("console", lambda message: console_errors.append(message.text) if message.type == "error" else None)
    page.on("pageerror", lambda error: page_errors.append(str(error)))

    page.goto("http://127.0.0.1:8885", wait_until="networkidle")
    wait_for_text(page, "#coreStatusText", "电影示例已载入")
    assert page.locator("#statNodes").inner_text().strip() == "4"
    assert page.locator("#statEdges").inner_text().strip() == "3"
    assert page.locator("#graphEmpty").is_hidden()
    page.locator("#runQuery").click()
    wait_for_text(page, "#coreStatusText", "查询完成")
    assert page.locator("#resultsCount").inner_text().strip() == "2 行"
    assert page.locator("#resultsBody tr").count() == 2
    assert page.locator("#planStatus").inner_text().strip() == "QueryPlan 已生成"
    assert page.locator("#planSteps li").count() > 0
    highlighted_nodes = page.locator("#graphViewport .graph-node.is-highlighted").count()
    assert highlighted_nodes >= 2, highlighted_nodes
    page.locator("#resultsBody .row-locate").first.click()
    assert page.locator("#graphViewport .graph-node.is-highlighted").count() >= 2

    page.screenshot(path=str(OUT / "query-workbench-desktop.png"), full_page=True)
    page.set_viewport_size({"width": 390, "height": 844})
    page.wait_for_timeout(250)
    overflow = page.evaluate("document.documentElement.scrollWidth - window.innerWidth")
    assert overflow <= 1, f"mobile horizontal overflow: {overflow}"
    page.screenshot(path=str(OUT / "query-workbench-mobile.png"), full_page=True)

    assert not console_errors, console_errors
    assert not page_errors, page_errors
    result = {
        "nodes": 4,
        "edges": 3,
        "query_rows": 2,
        "plan_steps": page.locator("#planSteps li").count(),
        "highlighted_nodes": highlighted_nodes,
        "mobile_overflow_px": overflow,
        "console_errors": console_errors,
        "page_errors": page_errors,
        "screenshots": [
            "submission/evidence/query-workbench-desktop.png",
            "submission/evidence/query-workbench-mobile.png",
        ],
    }
    (OUT / "query-workbench-browser.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(json.dumps(result, ensure_ascii=False, indent=2))
    browser.close()
