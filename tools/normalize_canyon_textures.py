#!/usr/bin/env python3
"""Normalize DDS references for all extracted canyon/touge COLLADA meshes."""
from pathlib import Path, PurePosixPath
import argparse
import html
import json
import re

HASH_PREFIX = re.compile(r"^(?:_x|0x)[0-9a-f]{8}_", re.IGNORECASE)
PATTERN = re.compile(r"(<init_from\s*>)(.*?)(</init_from\s*>)", re.IGNORECASE | re.DOTALL)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mesh-dir", required=True, type=Path)
    parser.add_argument("--texture-dir", required=True, type=Path)
    parser.add_argument("--report", required=True, type=Path)
    args = parser.parse_args()

    available = {}
    for path in sorted(args.texture_dir.rglob("*.dds"), key=lambda item: item.as_posix().casefold()):
        available.setdefault(path.name.casefold(), path)

    totals = {"dae_files": 0, "references": 0, "normalized": 0, "unresolved": []}
    per_file = []
    for dae in sorted(args.mesh_dir.glob("*.dae")):
        source = dae.read_text(encoding="utf-8-sig")
        count = 0
        references = 0

        def replace(match):
            nonlocal count, references
            raw = html.unescape(match.group(2).strip())
            if ".dds" not in raw.casefold():
                return match.group(0)
            references += 1
            basename = PurePosixPath(raw.replace(chr(92), "/")).name
            basename = HASH_PREFIX.sub("", basename)
            candidate = available.get(basename.casefold())
            if candidate is None:
                totals["unresolved"].append({
                    "dae": dae.name, "raw_reference": raw, "normalized_basename": basename
                })
                return match.group(0)
            relative = Path("..") / "Textures" / candidate.relative_to(args.texture_dir)
            count += 1
            return match.group(1) + relative.as_posix() + match.group(3)

        rewritten = PATTERN.sub(replace, source)
        dae.write_text(rewritten, encoding="utf-8")
        totals["dae_files"] += 1
        totals["references"] += references
        totals["normalized"] += count
        per_file.append({"file": dae.name, "references": references, "normalized": count})

    result = {
        **totals,
        "unique_dds_available": len(available),
        "per_file": per_file,
    }
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(result, indent=2))
    print(json.dumps(result, indent=2))
    if totals["unresolved"]:
        raise SystemExit(f"Unresolved DDS references: {len(totals['unresolved'])}")
    if totals["references"] != totals["normalized"]:
        raise SystemExit("Not all COLLADA DDS references were normalized")
    print(f"PASS: normalized {totals['normalized']} DDS references across {totals['dae_files']} meshes")


if __name__ == "__main__":
    main()
