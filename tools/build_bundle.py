#!/usr/bin/env python3
"""Build rbxscripts_bundle.lua: Redirectory.lua + every registered script embedded.

The bundle runs the same registry logic but reads script bodies from an
embedded table, so it works with zero network access (and still falls back to
GitHub for unregistered/forced entries).
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUNDLE_NAME = "rbxscripts_bundle.lua"
BUNDLE_URL = "https://raw.githubusercontent.com/KevinAwesomeCoding/rbxscripts/refs/heads/main/" + BUNDLE_NAME


def lua_quote(text: str) -> str:
    # Lua %q-compatible escaping of a whole file body.
    out = []
    for ch in text:
        o = ord(ch)
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        elif o < 32 or o == 127:
            out.append("\\%d" % o)
        else:
            out.append(ch)
    return '"' + "".join(out) + '"'


def main() -> int:
    src = (ROOT / "Redirectory.lua").read_text(encoding="utf-8")

    # Collect every repo-relative file path referenced in the registry.
    files = re.findall(r'files\s*=\s*\{([^}]*)\}', src, flags=re.S)
    paths = []
    for block in files:
        for m in re.finditer(r'"([^"]+)"', block):
            p = m.group(1)
            if p.startswith("http"):
                continue
            if p not in paths:
                paths.append(p)

    embedded = {}
    missing = []
    for p in paths:
        fp = ROOT / p
        if fp.is_file():
            embedded[p] = fp.read_text(encoding="utf-8")
        else:
            missing.append(p)

    if missing:
        print("MISSING:", missing, file=sys.stderr)
        return 1

    table_lines = ["local EMBEDDED = {"]
    for p in paths:
        table_lines.append("\t[%s] = %s," % (lua_quote(p), lua_quote(embedded[p])))
    table_lines.append("}")
    embedded_lua = "\n".join(table_lines)

    # Inject SELF_URL so the teleport bootstrap reloads the bundle, not the bare loader.
    anchor = "local CACHE_DIR = \"rbxscripts_cache\""
    if anchor not in src:
        print("anchor CACHE_DIR not found", file=sys.stderr)
        return 1
    src = src.replace(
        anchor,
        anchor + "\nlocal SELF_URL = " + lua_quote(BUNDLE_URL),
        1,
    )

    # Teleport bootstrap: prefer SELF_URL over Redirectory.lua.
    old_bs = '    local url = RAW_BASE .. "Redirectory.lua"'
    if old_bs not in src:
        print("bootstrap anchor not found", file=sys.stderr)
        return 1
    src = src.replace(
        old_bs,
        '    local url = SELF_URL or (RAW_BASE .. "Redirectory.lua")',
        1,
    )

    # Embedded table + fetch hook.
    fetch_anchor = "local function fetch(file)"
    if fetch_anchor not in src:
        print("fetch anchor not found", file=sys.stderr)
        return 1
    src = src.replace(
        fetch_anchor,
        embedded_lua + "\n\n" + fetch_anchor,
        1,
    )

    fetch_body_anchor = "    local url = url_for(file)"
    if fetch_body_anchor not in src:
        print("fetch body anchor not found", file=sys.stderr)
        return 1
    src = src.replace(
        fetch_body_anchor,
        "    local pre = EMBEDDED[file]\n"
        "    if pre and usable_body(pre) then return pre, \"bundle\" end\n\n"
        + fetch_body_anchor,
        1,
    )

    out = ROOT / BUNDLE_NAME
    out.write_text(src, encoding="utf-8")
    size = out.stat().st_size
    print("wrote", out, size, "bytes;", len(paths), "scripts embedded")
    for p in paths:
        print("  -", p, len(embedded[p]), "bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
