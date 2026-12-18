#!/usr/bin/env python3
"""Prüft alle cua-driver-Fähigkeiten auf diesem Mac und berichtet, was vorhanden/getestet/fehlt.

Aufruf: python3 scripts/cua-check.py [--json]
Nutzt die CLI des laufenden cua-driver-Daemons (gleicher Codepfad wie MCP/SDK) und
führt nur ungefährliche Lese-Aufrufe aus (keine Klicks, kein Tippen, kein Clipboard-Inhalt).
"""
from __future__ import annotations

import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time

CUA = shutil.which("cua-driver") or os.path.expanduser("~/.local/bin/cua-driver")

CATS = {
    "Apps & Fenster": [
        "list_apps", "list_windows", "launch_app", "kill_app", "bring_to_front",
        "set_window_frame", "invoke_menu", "get_window_state", "verify_state",
        "agent_display", "start_session", "get_session", "list_sessions", "end_session",
        "get_guide", "get_screen_size", "get_cursor_position", "get_desktop_state",
        "zoom", "clipboard_read", "clipboard_write", "get_config", "set_config",
        "health_report", "check_permissions", "check_for_update", "install_extension",
    ],
    "Aktionen": [
        "click", "double_click", "right_click", "drag", "type_text", "press_key",
        "hotkey", "set_value", "scroll", "move_cursor", "run_steps", "run_script",
    ],
    "Agent-Cursor": [
        "set_agent_cursor_enabled", "set_agent_cursor_motion", "set_agent_cursor_theme",
        "set_agent_cursor_badge", "get_agent_cursor_state",
    ],
    "Browser (CDP)": [
        "page", "get_browser_state", "browser_prepare", "browser_navigate",
        "browser_motion_policy", "browser_click", "browser_type", "browser_select",
        "browser_dialog", "browser_set_input_files", "browser_download", "browser_pointer",
    ],
    "Aufzeichnung": ["start_recording", "stop_recording", "get_recording_state", "replay_trajectory"],
    "Perception / Alt": ["parse_visual_regions", "get_accessibility_tree"],
    "Wartung / Setup": ["get_config", "set_config", "check_permissions", "health_report",
                         "check_for_update", "install_extension", "get_guide"],
}
DEPRECATED = {"get_accessibility_tree", "replay_trajectory", "install_ffmpeg"}


def run(cmd: list[str], timeout: float = 20, json_in: str | None = None):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                           input=json_in)
        return p.returncode, p.stdout or "", p.stderr or ""
    except subprocess.TimeoutExpired:
        return 124, "", "timeout"
    except Exception as e:  # noqa: BLE001
        return 1, "", repr(e)


def call(tool: str, args: dict | None = None, timeout: float = 25):
    a = json.dumps(args or {})
    rc, out, err = run([CUA, "call", tool, a], timeout=timeout)
    data = None
    if rc == 0:
        try:
            data = json.loads(out)
        except Exception:
            data = None
    return rc == 0, out, err, data


def main() -> int:
    as_json = "--json" in sys.argv[1:]
    report: dict = {"ts": time.strftime("%Y-%m-%d %H:%M:%S"), "checks": {}, "tools": {}}

    # 1) Version / Daemon / Rechte / Config
    rc, out, _ = run([CUA, "--version"])
    report["version"] = out.strip().splitlines()[0] if out.strip() else "?"
    rc, out, err = run([CUA, "status"])
    report["daemon"] = "running" if "daemon is running" in out else "not running"
    report["status_text"] = out.strip()
    rc, out, err = run([CUA, "permissions", "status", "--json"])
    try:
        perm = json.loads(out)
    except Exception:
        perm = {}
    report["permissions"] = {k: perm.get(k) for k in ("accessibility", "screen_recording", "daemon_running")}
    rc, out, err = run([CUA, "config", "show"])
    try:
        report["config"] = json.loads(out)
    except Exception:
        report["config"] = {}

    # 2) Tool-Katalog
    rc, out, err = run([CUA, "list-tools"])
    catalog: dict[str, str] = {}
    for line in out.splitlines():
        if ": " in line:
            name, desc = line.split(": ", 1)
            if name.strip().replace("-", "_"):
                catalog[name.strip()] = desc.strip()
    report["tool_count"] = len(catalog)

    # 3) Live-Tests (nur Lesen)
    live: dict[str, str] = {}
    ok, out, err, data = call("get_screen_size")
    live["get_screen_size"] = f"OK {data}" if ok and data else f"FEHLER rc? {err[:80] or out[:80]}"
    ok, out, err, data = call("get_cursor_position")
    live["get_cursor_position"] = "OK" if ok else f"FEHLER {err[:80] or out[:80]}"
    ok, out, err, data = call("list_apps")
    if ok and data:
        apps = data.get("apps") if isinstance(data, dict) else None
        live["list_apps"] = f"OK {len(apps)} Apps" if apps is not None else "OK"
    else:
        live["list_apps"] = f"FEHLER {err[:80] or out[:80]}"
    windows = []
    ok, out, err, data = call("list_windows")
    if ok and data:
        windows = data.get("windows") or []
        live["list_windows"] = f"OK {len(windows)} Fenster"
    else:
        live["list_windows"] = f"FEHLER {err[:80] or out[:80]}"
    with tempfile.TemporaryDirectory() as td:
        shot = os.path.join(td, "desktop.png")
        ok, out, err, data = call("get_desktop_state", {"screenshot_out_file": shot, "max_image_dimension": 400})
        if ok and os.path.exists(shot) and os.path.getsize(shot) > 0:
            live["get_desktop_state"] = f"OK Screenshot {os.path.getsize(shot)} Bytes"
        else:
            live["get_desktop_state"] = f"FEHLER {err[:80] or out[:80]}"
    target = None
    for w in windows:
        if w.get("is_on_screen") and w.get("layer") == 0 and w.get("title"):
            target = w
            break
    if target:
        ok, out, err, data = call("get_window_state", {"pid": target["pid"], "window_id": target["window_id"],
                                                       "include_screenshot": False, "max_elements": 10})
        if ok:
            live["get_window_state"] = f"OK ({target.get('app_name')}: {str(target.get('title'))[:30]})"
        else:
            live["get_window_state"] = f"FEHLER {err[:80] or out[:80]}"
    else:
        live["get_window_state"] = "nicht getestet (kein passendes Fenster)"
    ok, out, err, data = call("get_recording_state")
    live["get_recording_state"] = "OK" if ok else f"FEHLER {err[:80] or out[:80]}"
    ok, out, err, data = call("get_config")
    live["get_config"] = "OK" if ok else f"FEHLER {err[:80] or out[:80]}"
    ok, out, err, data = call("health_report", timeout=25)
    live["health_report"] = "OK" if ok else f"FEHLER {err[:80] or out[:80]}"
    report["live"] = live

    # 4) Integration
    integ = {}
    venv_py = os.path.expanduser("~/.venvs/cua-driver/bin/python")
    if os.path.exists(venv_py):
        rc, out, _ = run([venv_py, "-c", "import importlib.metadata as m; print(m.version('cua-driver'))"])
        integ["python_sdk"] = out.strip() if rc == 0 and out.strip() else "FEHLT"
    else:
        integ["python_sdk"] = "installiert" if run([sys.executable, "-c", "import cua_driver"])[0] == 0 else "FEHLT"
    for label, p in [("pi_cua_global", "~/.pi/agent/npm/node_modules/@edlsh/pi-cua/package.json"),
                     ("cua_core_global", "~/.pi/agent/npm/node_modules/@edlsh/cua-core/package.json"),
                     ("pi_cua_project", "~/AI Agent runs/pi/cua/.pi/npm/node_modules/@edlsh/pi-cua/package.json")]:
        pp = os.path.expanduser(p)
        try:
            integ[label] = json.load(open(pp)).get("version", "?")
        except Exception:
            integ[label] = "FEHLT"
    try:
        mcp = json.load(open(os.path.expanduser("~/.pi/agent/mcp.json")))
        integ["pi_mcp_cua"] = "eingetragen" if "cua-driver" in (mcp.get("mcpServers") or {}) else "FEHLT"
    except Exception:
        integ["pi_mcp_cua"] = "FEHLT"
    jev = os.path.expanduser("~/.pi/agent/npm/node_modules/@edlsh/cua-core/dist/jev.js")
    try:
        integ["jev_patch"] = "OK" if "api.typesafe.ai" in open(jev, errors="ignore").read() else "FEHLT (setup-jev.sh)"
    except Exception:
        integ["jev_patch"] = "FEHLT"
    integ["chrome"] = "da" if os.path.exists("/Applications/Google Chrome.app") else "fehlt"
    _, ps_out, _ = run(["ps", "-axo", "command="])
    integ["browser_grant"] = "ja" if any("cua-driver serve" in l and "--grant existing-profile" in l for l in ps_out.splitlines()) else "nein (scripts/cua-daemon.sh)"
    integ["chrome_running"] = "ja" if run(["pgrep", "-x", "Google Chrome"])[0] == 0 else "nein"
    report["integration"] = integ

    # 5) Tools bewerten
    tools = {}
    seen = set()
    for cat, names in CATS.items():
        for name in names:
            if name in catalog and name not in seen:
                seen.add(name)
                if name in DEPRECATED:
                    status = "❌ veraltet"
                elif name in live:
                    status = "✅ live: " + live[name]
                else:
                    status = "✅ vorhanden (nicht ausgeführt)"
                tools[name] = {"cat": cat, "desc": catalog.get(name, ""), "status": status}
    for name, desc in catalog.items():
        if name not in seen:
            tools[name] = {"cat": "Sonstige", "desc": desc,
                           "status": "❌ veraltet" if name in DEPRECATED else "✅ vorhanden (nicht ausgeführt)"}
    report["tools"] = tools

    if as_json:
        print(json.dumps(report, ensure_ascii=False, indent=2))
        return 0

    print(f"# Cua-Driver-Check ({report['ts']})")
    print(f"- Version: {report['version']} · Daemon: {report['daemon']} · Tools im Katalog: {report['tool_count']}")
    print(f"- Rechte: {report['permissions']}")
    print("- Integration: " + " · ".join(f"{k}={v}" for k, v in integ.items()))
    print()
    print("| Kategorie | Tool | Beschreibung | Status |")
    print("|---|---|---|---|")
    for name, info in tools.items():
        d = info["desc"].replace("|", "/")[:110]
        print(f"| {info['cat']} | `{name}` | {d} | {info['status']} |")
    ok = sum(1 for t in tools.values() if t["status"].startswith("✅"))
    bad = sum(1 for t in tools.values() if t["status"].startswith("❌"))
    print(f"\n**Zusammenfassung:** {ok} Tools vorhanden · {bad} veraltet · Katalog {report['tool_count']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
