#!/usr/bin/env python3
"""Attribute an lld-link /MAP file to libraries, objects, and symbol namespaces.

Measurement helper for issue #292. The map lists public and static symbols with
their section offset and contributing library/object. Symbol sizes are inferred
from the gap to the next symbol in the same section; bytes not preceded by a
symbol (padding, string literals, unnamed data) follow the preceding symbol's
library/object. This is an attribution of linked bytes, not a link-time audit.

Example:
    python tools/analyze_link_map.py out/hello.map --json out/map.json
"""

from __future__ import annotations

import argparse
import json
import re
import struct
import sys
from collections import defaultdict
from pathlib import Path

SECTION_RE = re.compile(
    r"^\s*([0-9a-fA-F]{4}):([0-9a-fA-F]{8})\s+([0-9a-fA-F]+)H?\s+(\S+)\s+(\S+)"
)
SYMBOL_RE = re.compile(
    r"^\s*([0-9a-fA-F]{4}):([0-9a-fA-F]{8})\s+(.*?)\s+([0-9a-fA-F]{16})(?:\s+(.*))?$"
)
LIB_RE = re.compile(r"([A-Za-z0-9_.+\-]+:[A-Za-z0-9_.+\-\\/]+|[A-Za-z0-9_.+\-]+\.obj|<[^>]+>)")

CRT_LIBS = {"libcmt", "libucrt", "libvcruntime", "libvcruntime140", "libucrtbase"}


def _pe_sections(image: Path) -> tuple[bytes, list[dict]]:
    data = image.read_bytes()
    pe_offset = struct.unpack_from("<I", data, 0x3C)[0]
    section_count = struct.unpack_from("<H", data, pe_offset + 6)[0]
    optional_size = struct.unpack_from("<H", data, pe_offset + 20)[0]
    section_table = pe_offset + 24 + optional_size
    sections = []
    for index in range(section_count):
        base = section_table + 40 * index
        name = data[base:base + 8].rstrip(b"\0").decode("ascii", errors="replace")
        raw_size = struct.unpack_from("<I", data, base + 16)[0]
        raw_pointer = struct.unpack_from("<I", data, base + 20)[0]
        sections.append({
            "id": f"{index + 1:04d}",
            "name": name,
            "raw_size": raw_size,
            "raw_pointer": raw_pointer,
        })
    return data, sections


def locate_embedded_assets(image: Path, asset_specs: list[str]) -> tuple[list[dict], list[dict]]:
    data, pe_sections = _pe_sections(image)
    found = []
    missing = []
    for spec in asset_specs:
        if "=" not in spec:
            continue
        name, asset_path = spec.split("=", 1)
        path = Path(asset_path)
        if not path.is_file():
            missing.append({"name": name, "path": asset_path})
            continue
        blob = path.read_bytes()
        if not blob or len(blob) > len(data):
            missing.append({"name": name, "path": asset_path})
            continue
        offset = data.find(blob)
        if offset < 0:
            missing.append({"name": name, "path": asset_path})
            continue
        for section in pe_sections:
            if section["raw_pointer"] <= offset < section["raw_pointer"] + max(section["raw_size"], 1):
                found.append({
                    "name": name,
                    "path": asset_path,
                    "bytes": len(blob),
                    "section": section["id"],
                    "offset": offset - section["raw_pointer"],
                    "file_offset": offset,
                })
                break
    return found, missing


def parse_map(path: Path, image: Path | None = None, asset_specs: list[str] | None = None,
              large_gap: int = 0) -> dict:
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    sections: dict[str, int] = {}
    for line in lines:
        match = SECTION_RE.match(line)
        if match:
            section_id, _offset, length_hex, name, _class = match.groups()
            sections[section_id] = sections.get(section_id, 0) + int(length_hex, 16)

    symbols: list[dict] = []
    in_symbols = False
    pending: dict | None = None

    def flush_pending() -> None:
        nonlocal pending
        if pending is not None:
            symbols.append(pending)
            pending = None

    for line in lines:
        if "Publics by Value" in line or line.strip() == "Static symbols":
            flush_pending()
            in_symbols = True
            continue
        if not in_symbols:
            continue
        if line.strip() == "":
            continue
        if line.startswith(" entry point") or line.startswith(" Timestamp"):
            flush_pending()
            continue
        match = SYMBOL_RE.match(line)
        if match:
            flush_pending()
            section_id, offset_hex, name, _va, rest = match.groups()
            if section_id == "0000":
                continue
            rest = (rest or "").strip()
            lib_match = LIB_RE.search(rest)
            pending = {
                "section": section_id,
                "offset": int(offset_hex, 16),
                "name": name.strip(),
                "lib": lib_match.group(1) if lib_match else "",
            }
            if pending["lib"]:
                flush_pending()
            continue
        if pending is not None and pending["lib"] == "":
            stripped = line.strip()
            if stripped and not stripped.startswith(("Address", "entry point")):
                pending["lib"] = stripped.split()[0]
                flush_pending()
    flush_pending()

    embedded = []
    missing_assets = []
    if image is not None and asset_specs:
        embedded, missing_assets = locate_embedded_assets(image, asset_specs)
    for asset in embedded:
        symbols.append({
            "section": asset["section"],
            "offset": asset["offset"],
            "name": "embedded:" + asset["name"],
            "lib": "asset:" + asset["name"],
            "fixed_size": asset["bytes"],
        })
        symbols.append({
            "section": asset["section"],
            "offset": asset["offset"] + asset["bytes"],
            "name": "(after embedded asset " + asset["name"] + ")",
            "lib": "(after-embedded-asset)",
        })

    # Deduplicate addresses (a public symbol can repeat in Static symbols) and
    # keep the first label.
    by_section: dict[str, dict[int, dict]] = defaultdict(dict)
    for symbol in symbols:
        table = by_section[symbol["section"]]
        if symbol["offset"] not in table:
            table[symbol["offset"]] = symbol

    total_size = sum(sections.values())
    attributed = 0
    unassigned = 0
    by_lib: dict[str, dict] = defaultdict(lambda: {"bytes": 0, "symbols": 0})
    by_group: dict[str, int] = defaultdict(int)
    by_symbol_sizes: list[dict] = []
    for section_id, section_size in sections.items():
        table = by_section.get(section_id, {})
        offsets = sorted(offset for offset in table if offset < section_size)
        if not offsets:
            unassigned += section_size
            continue
        if offsets[0] > 0:
            unassigned += offsets[0]
        for index, offset in enumerate(offsets):
            next_offset = offsets[index + 1] if index + 1 < len(offsets) else section_size
            size = max(0, next_offset - offset)
            symbol = table[offset]
            if "fixed_size" in symbol:
                size = min(size, int(symbol["fixed_size"]))
            lib = symbol["lib"] or "(unknown)"
            library = lib.split(":", 1)[0] if ":" in lib else lib
            if library.endswith(".obj"):
                library = "app/odin-object"
            if large_gap > 0 and size > large_gap and section_id != "0001" \
                    and library in ("app/odin-object", "(after-embedded-asset)") \
                    and not symbol["name"].startswith("embedded:"):
                by_lib["(unnamed data/literal gap)"]["bytes"] += size
                by_lib["(unnamed data/literal gap)"]["symbols"] += 1
                by_group["unnamed data/literal gap"] += size
                attributed += size
                by_symbol_sizes.append({
                    "name": f"(unnamed gap after {symbol['name']})",
                    "bytes": size,
                    "section": section_id,
                    "offset": offset,
                    "library": "(unnamed data/literal gap)",
                    "object": lib,
                })
                continue
            by_lib[library]["bytes"] += size
            by_lib[library]["symbols"] += 1
            group = namespace_group(symbol["name"], library)
            by_group[group] += size
            attributed += size
            by_symbol_sizes.append({
                "name": symbol["name"],
                "bytes": size,
                "section": section_id,
                "offset": offset,
                "library": library,
                "object": lib,
            })

    by_symbol_sizes.sort(key=lambda item: item["bytes"], reverse=True)
    lib_rows = [
        {"library": library, "bytes": data["bytes"], "symbols": data["symbols"]}
        for library, data in sorted(by_lib.items(), key=lambda item: item[1]["bytes"], reverse=True)
    ]
    group_rows = [
        {"group": group, "bytes": size}
        for group, size in sorted(by_group.items(), key=lambda item: item[1], reverse=True)
    ]
    return {
        "map": str(path),
        "section_bytes": total_size,
        "attributed_bytes": attributed,
        "unassigned_leading_bytes": unassigned,
        "sections": sections,
        "libraries": lib_rows,
        "groups": group_rows,
        "top_symbols": by_symbol_sizes[:80],
        "symbol_count": len(symbols),
        "embedded_assets": embedded,
        "missing_assets": missing_assets,
    }


def namespace_group(symbol_name: str, library: str) -> str:
    if library.startswith("asset:"):
        return "embedded asset: " + library.split(":", 1)[1]
    if library == "(after-embedded-asset)":
        return "unnamed data after embedded asset"
    if library.startswith("accesskit"):
        return "accesskit (static Rust library)"
    if library in CRT_LIBS:
        return "MSVC runtime (" + library + ")"
    if library not in ("app/odin-object", "(unknown)"):
        if library.endswith(".lib"):
            return library[:-4]
        return library
    if symbol_name.startswith(("__", "?", "_")):
        return "Odin/CRT compiler support"
    if "::" in symbol_name:
        head = symbol_name.split("::", 1)[0]
        head = re.sub(r"^\(([^)]*)\)::$", r"\1", head)
        return head
    if "[" in symbol_name and ".odin]" in symbol_name:
        return symbol_name.split("::", 1)[0]
    return "Odin app/object symbols"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("map_file", type=Path)
    parser.add_argument("--json", type=Path)
    parser.add_argument("--top", type=int, default=20)
    parser.add_argument("--image", type=Path, help="PE image used to locate embedded asset bytes")
    parser.add_argument("--asset", action="append", default=[], metavar="NAME=PATH",
                        help="embedded asset to locate in --image (repeatable)")
    parser.add_argument("--large-gap", type=int, default=0,
                        help="attribute gaps above this many bytes to unnamed data instead of the previous symbol")
    args = parser.parse_args()
    report = parse_map(args.map_file, image=args.image, asset_specs=args.asset,
                       large_gap=args.large_gap)
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"{args.map_file}: sections={report['section_bytes']} attributed={report['attributed_bytes']} "
          f"unassigned_leading={report['unassigned_leading_bytes']}")
    print("libraries:")
    for row in report["libraries"]:
        print(f"  {row['library']:<24} {row['bytes']:>10}  ({row['symbols']} symbols)")
    print("groups:")
    for row in report["groups"][:args.top]:
        print(f"  {row['group']:<32} {row['bytes']:>10}")
    print("top symbols:")
    for row in report["top_symbols"][:args.top]:
        print(f"  {row['bytes']:>9}  {row['name']}  [{row['library']}]")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:  # pragma: no cover - CLI error path
        print(f"error: {exc}", file=sys.stderr)
        sys.exit(1)
