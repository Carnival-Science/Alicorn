#!/usr/bin/env python3
"""Audit a Windows PE image: sections, debug/PDB metadata, and import table.

Measurement helper for issue #292 (binary size and dependency breakdown).
Uses only the Python standard library so it runs without Visual Studio tools.

Examples:
    python tools/audit_pe_imports.py out/hello.exe
    python tools/audit_pe_imports.py out/package/App.exe --json out/pe.json
"""

from __future__ import annotations

import argparse
import json
import math
import struct
import sys
from pathlib import Path


def _u16(data: bytes, offset: int) -> int:
    return struct.unpack_from("<H", data, offset)[0]


def _u32(data: bytes, offset: int) -> int:
    return struct.unpack_from("<I", data, offset)[0]


def _u64(data: bytes, offset: int) -> int:
    return struct.unpack_from("<Q", data, offset)[0]


def _cstring(data: bytes, offset: int, limit: int = 4096) -> str:
    end = offset
    bound = min(len(data), offset + limit)
    while end < bound and data[end] != 0:
        end += 1
    return data[offset:end].decode("ascii", errors="replace")


def _entropy(blob: bytes) -> float:
    if not blob:
        return 0.0
    counts = [0] * 256
    for value in blob:
        counts[value] += 1
    total = len(blob)
    entropy = 0.0
    for count in counts:
        if count:
            probability = count / total
            entropy -= probability * math.log2(probability)
    return round(entropy, 3)


def _rva_to_offset(rva: int, sections: list[dict]) -> int:
    for section in sections:
        span = max(section["virtual_size"], section["raw_size"])
        if section["virtual_address"] <= rva < section["virtual_address"] + span:
            offset = section["raw_pointer"] + (rva - section["virtual_address"])
            if 0 <= offset < section["_file_size"]:
                return offset
    raise ValueError(f"RVA 0x{rva:x} is not mapped by a section")


def _imports(data: bytes, import_rva: int, sections: list[dict]) -> list[dict]:
    if import_rva == 0:
        return []
    result = []
    descriptor_offset = _rva_to_offset(import_rva, sections)
    index = 0
    while descriptor_offset + 20 * (index + 1) <= len(data):
        base = descriptor_offset + 20 * index
        original_first_thunk = _u32(data, base)
        name_rva = _u32(data, base + 12)
        first_thunk = _u32(data, base + 16)
        if original_first_thunk == 0 and name_rva == 0 and first_thunk == 0:
            break
        if name_rva == 0:
            index += 1
            continue
        dll_name = _cstring(data, _rva_to_offset(name_rva, sections))
        thunk_rva = original_first_thunk or first_thunk
        functions = []
        thunk_offset = _rva_to_offset(thunk_rva, sections) if thunk_rva else None
        ordinal_count = 0
        if thunk_offset is not None:
            for thunk_index in range(65536):
                entry_offset = thunk_offset + 8 * thunk_index
                if entry_offset + 8 > len(data):
                    break
                entry = _u64(data, entry_offset)
                if entry == 0:
                    break
                if entry & (1 << 63):
                    ordinal = entry & 0xFFFF
                    functions.append(f"#{ordinal}")
                    ordinal_count += 1
                else:
                    hint_name_rva = entry & 0x7FFFFFFF
                    try:
                        name_offset = _rva_to_offset(hint_name_rva, sections)
                    except ValueError:
                        break
                    hint = _u16(data, name_offset)
                    name = _cstring(data, name_offset + 2)
                    functions.append(name)
                    _ = hint
            if thunk_index >= 65535:
                raise ValueError(f"unterminated thunk table for {dll_name}")
        result.append({
            "dll": dll_name,
            "function_count": len(functions),
            "ordinal_count": ordinal_count,
            "functions": sorted(functions),
        })
        index += 1
        if index > 4096:
            raise ValueError("unterminated import descriptor table")
    return sorted(result, key=lambda item: item["dll"].lower())


def audit(path: Path) -> dict:
    data = path.read_bytes()
    if len(data) < 128 or data[:2] != b"MZ":
        raise ValueError(f"not a PE image: {path}")
    pe_offset = _u32(data, 0x3C)
    if data[pe_offset:pe_offset + 4] != b"PE\0\0":
        raise ValueError(f"missing PE signature: {path}")
    machine = _u16(data, pe_offset + 4)
    section_count = _u16(data, pe_offset + 6)
    timestamp = _u32(data, pe_offset + 8)
    symbol_table_pointer = _u32(data, pe_offset + 12)
    symbol_count = _u32(data, pe_offset + 16)
    optional_size = _u16(data, pe_offset + 20)
    characteristics = _u16(data, pe_offset + 22)
    optional_start = pe_offset + 24
    magic = _u16(data, optional_start)
    if magic == 0x20B:
        directory_offset = 112
        image_base = _u64(data, optional_start + 24)
    elif magic == 0x10B:
        directory_offset = 96
        image_base = _u32(data, optional_start + 28)
    else:
        raise ValueError(f"unsupported PE optional-header magic 0x{magic:x}")
    section_alignment = _u32(data, optional_start + 32)
    file_alignment = _u32(data, optional_start + 36)
    size_of_image = _u32(data, optional_start + 56)
    checksum = _u32(data, optional_start + 64)
    subsystem = _u16(data, optional_start + 68)
    dll_characteristics = _u16(data, optional_start + 70)

    sections = []
    section_table = optional_start + optional_size
    for index in range(section_count):
        base = section_table + 40 * index
        name = data[base:base + 8].rstrip(b"\0").decode("ascii", errors="replace")
        virtual_size = _u32(data, base + 8)
        virtual_address = _u32(data, base + 12)
        raw_size = _u32(data, base + 16)
        raw_pointer = _u32(data, base + 20)
        section_characteristics = _u32(data, base + 36)
        raw_end = min(len(data), raw_pointer + raw_size)
        raw_blob = data[raw_pointer:raw_end] if raw_end > raw_pointer else b""
        sections.append({
            "name": name,
            "virtual_size": virtual_size,
            "virtual_address": virtual_address,
            "raw_size": raw_size,
            "raw_pointer": raw_pointer,
            "characteristics": section_characteristics,
            "file_bytes": len(raw_blob),
            "entropy": _entropy(raw_blob),
            "_file_size": len(data),
        })

    def directory(index: int) -> tuple[int, int]:
        position = optional_start + directory_offset + 8 * index
        return _u32(data, position), _u32(data, position + 4)

    export_rva, export_size = directory(0)
    import_rva, import_size = directory(1)
    resource_rva, resource_size = directory(2)
    debug_rva, debug_size = directory(6)
    load_config_rva, load_config_size = directory(10)
    delay_import_rva, delay_import_size = directory(13)

    debug_entries = []
    if debug_rva and debug_size and debug_size >= 28:
        try:
            debug_offset = _rva_to_offset(debug_rva, sections)
            entry_count = min(debug_size // 28, 32)
            for index in range(entry_count):
                base = debug_offset + 28 * index
                if base + 28 > len(data):
                    break
                debug_characteristics = _u32(data, base)
                entry_timestamp = _u32(data, base + 4)
                entry_major = _u16(data, base + 8)
                entry_minor = _u16(data, base + 10)
                entry_type = _u32(data, base + 12)
                data_size = _u32(data, base + 16)
                address_of_raw_data = _u32(data, base + 20)
                pointer_to_raw_data = _u32(data, base + 24)
                entry = {
                    "type": entry_type,
                    "size": data_size,
                    "characteristics": debug_characteristics,
                    "timestamp": entry_timestamp,
                    "major": entry_major,
                    "minor": entry_minor,
                }
                if entry_type == 2 and data_size >= 24:
                    payload_offset = pointer_to_raw_data
                    if payload_offset == 0 and address_of_raw_data:
                        try:
                            payload_offset = _rva_to_offset(address_of_raw_data, sections)
                        except ValueError:
                            payload_offset = 0
                    if payload_offset and payload_offset + 24 <= len(data):
                        pdb_path = _cstring(data, payload_offset + 24, 512)
                        age = _u32(data, payload_offset + 8)
                        entry["codeview"] = {"pdb_path": pdb_path, "age": age}
                debug_entries.append(entry)
        except ValueError:
            pass

    imports = _imports(data, import_rva, sections) if import_rva else []
    for section in sections:
        del section["_file_size"]

    return {
        "path": str(path),
        "file_bytes": len(data),
        "machine": {0x8664: "x86_64", 0xAA64: "arm64", 0x14C: "x86"}.get(machine, f"0x{machine:x}"),
        "timestamp": timestamp,
        "image_base": image_base,
        "size_of_image": size_of_image,
        "checksum": checksum,
        "subsystem": subsystem,
        "dll_characteristics": dll_characteristics,
        "characteristics": characteristics,
        "section_alignment": section_alignment,
        "file_alignment": file_alignment,
        "coff_symbol_table_pointer": symbol_table_pointer,
        "coff_symbol_count": symbol_count,
        "export_directory": {"rva": export_rva, "size": export_size},
        "import_directory": {"rva": import_rva, "size": import_size},
        "resource_directory": {"rva": resource_rva, "size": resource_size},
        "load_config_directory": {"rva": load_config_rva, "size": load_config_size},
        "delay_import_directory": {"rva": delay_import_rva, "size": delay_import_size},
        "debug_entries": debug_entries,
        "pdb_path": next((entry["codeview"]["pdb_path"] for entry in debug_entries
                          if "codeview" in entry), None),
        "sections": sections,
        "import_dlls": [item["dll"] for item in imports],
        "import_function_count": sum(item["function_count"] for item in imports),
        "imports": imports,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("images", nargs="+", type=Path)
    parser.add_argument("--json", type=Path, help="write the full audit JSON to this file")
    parser.add_argument("--functions", action="store_true", help="print imported function names")
    args = parser.parse_args()
    reports = [audit(path) for path in args.images]
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(reports if len(reports) > 1 else reports[0], indent=2),
                             encoding="utf-8")
    for report in reports:
        pdb = report["pdb_path"] or "(none)"
        print(f"{report['path']}: {report['file_bytes']} bytes, {report['machine']}, "
              f"coff_symbols={report['coff_symbol_count']}, pdb={pdb}")
        for section in report["sections"]:
            print(f"  section {section['name']:<8} raw={section['file_bytes']:>9} "
                  f"vsize={section['virtual_size']:>9} entropy={section['entropy']:.3f}")
        print(f"  imports: {len(report['imports'])} DLLs, "
              f"{report['import_function_count']} functions")
        for item in report["imports"]:
            print(f"    {item['dll']}: {item['function_count']} functions")
            if args.functions:
                for function in item["functions"]:
                    print(f"      {function}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:  # pragma: no cover - CLI error path
        print(f"error: {exc}", file=sys.stderr)
        sys.exit(1)
