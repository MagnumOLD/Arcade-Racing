#!/usr/bin/env python3
"""Normalize only the recovered TNDRIFTC touge road COLLADA texture paths."""
import argparse
import html
import re
from pathlib import Path, PurePosixPath

HASH_PREFIX = re.compile(r"^(?:_x|0x)[0-9a-f]{8}_", re.IGNORECASE)
PATTERN = re.compile(r"(<init_from\\s*>)(.*?)(</init_from\\s*>)", re.IGNORECASE | re.DOTALL)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mesh-dir", required=True, type=Path)
    parser.add_argument("--texture-dir", required=True, type=Path)
    args = parser.parse_args()
    available = {}
    for path in args.texture_dir.rglob("*.dds"):
        available.setdefault(path.name.casefold(), path)
    total = 0
    unresolved = []
    for dae in sorted(args.mesh_dir.glob("RD_TNDRIFTC_TOUGE_*.dae")):
        source = dae.read_text(encoding="utf-8-sig")
        count = 0
        def replace(match):
            nonlocal count
            raw = html.unescape(match.group(2).strip())
            if ".dds" not in raw.casefold():
                return match.group(0)
            basename = PurePosixPath(raw.replace(chr(92), "/")).name
            basename = HASH_PREFIX.sub("", basename)
            candidate = available.get(basename.casefold())
            if candidate is None:
                unresolved.append(f"{dae.name}: {raw} -> {basename}")
                return match.group(0)
            relative = Path("..") / "Textures" / candidate.relative_to(args.texture_dir)
            count += 1
            return match.group(1) + relative.as_posix() + match.group(3)
        rewritten = PATTERN.sub(replace, source)
        dae.write_text(rewritten, encoding="utf-8")
        total += count
        print(f"{dae.name}: normalized {count} DDS references")
    if unresolved:
        raise SystemExit("Unresolved references:\\n" + "\\n".join(unresolved))
    if total != 11:
        raise SystemExit(f"Expected 11 DDS references across two road meshes, found {total}")
    print(f"PASS: normalized {total} DDS references; all resolved to recovered texture files")

if __name__ == "__main__":
    main()
