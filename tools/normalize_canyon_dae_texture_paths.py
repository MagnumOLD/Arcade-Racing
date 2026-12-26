#!/usr/bin/env python3
"""Rewrite absolute Carbon texture paths to portable COLLADA relative paths.

This operates on an extracted working copy only. It never changes the source
archive. The manifest maps every raw COLLADA init_from value to the exact
normalized DDS filename already present in the recovered package.
"""
import argparse
import csv
import html
import re
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mesh-dir", required=True)
    parser.add_argument("--texture-dir", required=True)
    parser.add_argument("--manifest", required=True)
    args = parser.parse_args()

    mapping = {}
    with Path(args.manifest).open(newline="", encoding="utf-8-sig") as handle:
        for row in csv.DictReader(handle):
            mapping[(Path(row["source_dae"]).name, row["collada_init_from_reference"])] = row["normalized_texture_filename"]

    mesh_dir = Path(args.mesh_dir)
    texture_dir = Path(args.texture_dir)
    pattern = re.compile(r"(<init_from\\s*>)(.*?)(</init_from\\s*>)", re.IGNORECASE | re.DOTALL)
    total = 0
    patched_files = 0
    unresolved = []

    for dae in sorted(mesh_dir.glob("*.dae")):
        source = dae.read_text(encoding="utf-8-sig")
        count = 0

        def replace(match):
            nonlocal count
            raw = html.unescape(match.group(2).strip())
            normalized = mapping.get((dae.name, raw))
            if normalized is None:
                unresolved.append(f"{dae.name}: unmapped reference {raw}")
                return match.group(0)
            if not (texture_dir / normalized).is_file():
                unresolved.append(f"{dae.name}: missing DDS {normalized}")
                return match.group(0)
            count += 1
            return match.group(1) + "../Textures/" + normalized + match.group(3)

        rewritten = pattern.sub(replace, source)
        if count:
            dae.write_text(rewritten, encoding="utf-8")
            patched_files += 1
            total += count

    if unresolved:
        raise SystemExit("Unresolved COLLADA texture references:\\n" + "\\n".join(unresolved[:50]))
    if patched_files != 38 or total != 204:
        raise SystemExit(f"Expected 204 references in 38 DAE files; got {total} in {patched_files}")
    print(f"PASS: normalized {total} COLLADA texture references across {patched_files} DAE files")
    print("PASS: every normalized DDS exists beside the DAE tree at ../Textures/")


if __name__ == "__main__":
    main()
