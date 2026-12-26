#!/usr/bin/env python3
"""Rewrite absolute Carbon texture paths to portable COLLADA relative paths.

Only modifies an extracted working copy; the source archive remains untouched.
Legacy hash prefixes are removed only when the resulting exact DDS basename
exists in the recovered sibling Textures directory.
"""
import argparse
import html
import re
from pathlib import Path


HASH_PREFIX = re.compile(r"^(?:_x|0x)[0-9a-fA-F]{8}_", re.IGNORECASE)
PATTERN = re.compile(r"(<init_from\\s*>)(.*?)(</init_from\\s*>)", re.IGNORECASE | re.DOTALL)


def normalize_reference(raw: str) -> str:
    basename = raw.replace("\\\\", "/").split("/")[-1]
    basename = HASH_PREFIX.sub("", basename)
    if basename.lower().endswith("_dds"):
        basename = basename[:-4] + ".dds"
    if not basename.lower().endswith(".dds"):
        basename += ".dds"
    return basename


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mesh-dir", required=True)
    parser.add_argument("--texture-dir", required=True)
    args = parser.parse_args()
    mesh_dir = Path(args.mesh_dir)
    texture_dir = Path(args.texture_dir)
    available = {path.name.lower(): path.name for path in texture_dir.glob("*.dds")}
    total = 0
    patched_files = 0
    unresolved = []

    for dae in sorted(mesh_dir.glob("*.dae")):
        source = dae.read_text(encoding="utf-8-sig")
        count = 0

        def replace(match):
            nonlocal count
            raw = html.unescape(match.group(2).strip())
            candidate = normalize_reference(raw)
            actual = available.get(candidate.lower())
            if actual is None:
                unresolved.append(f"{dae.name}: {raw} -> {candidate}")
                return match.group(0)
            count += 1
            return match.group(1) + "../Textures/" + actual + match.group(3)

        rewritten = PATTERN.sub(replace, source)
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
