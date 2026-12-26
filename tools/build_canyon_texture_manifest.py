#!/usr/bin/env python3
"""Resolve COLLADA texture aliases for the CTTOUGEA/CTTOUGED canyon candidates.

Example:
  python tools/build_canyon_texture_manifest.py \
    --resources-zip nfsc-canyon-touge.zip \
    --archive-index archive-index.txt \
    --output canyon_texture_reference_manifest.csv

Only Python's standard library is required.
"""
import argparse
import csv
import os
import re
import zipfile
from pathlib import PurePosixPath


def read_archive_index(path):
    result = {}
    text = open(path, encoding="utf-8-sig").read()
    if "\\n" in text and "\n" not in text:
        text = text.replace("\\n", "\n")
    for line in text.splitlines():
        match = re.match(r"\s*(\d+)\s+(levels/.*)", line)
        if match:
            result[match.group(2).lower()] = int(match.group(1))
    return result


def normalize_texture_reference(reference):
    basename = PurePosixPath(reference.replace("\\", "/")).name
    basename = re.sub(r"^(?:0x|_x)[0-9a-f]{8}_", "", basename, flags=re.I)
    if basename.lower().endswith("_dds"):
        basename = basename[:-4] + ".dds"
    if not basename.lower().endswith(".dds"):
        basename += ".dds"
    return basename


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--resources-zip", required=True)
    parser.add_argument("--archive-index", required=True)
    parser.add_argument("--output", default="canyon_texture_reference_manifest.csv")
    args = parser.parse_args()

    archive = read_archive_index(args.archive_index)
    by_basename = {}
    for path, size in archive.items():
        if path.lower().endswith(".dds"):
            by_basename.setdefault(PurePosixPath(path).name.lower(), []).append((path, size))

    rows = []
    unique_textures = set()
    with zipfile.ZipFile(args.resources_zip) as source:
        package_dds = {
            PurePosixPath(name).name.lower(): name
            for name in source.namelist()
            if name.lower().endswith(".dds")
        }
        for name in source.namelist():
            basename = PurePosixPath(name).name.upper()
            if not name.lower().endswith(".dae") or not (
                "CTTOUGEA" in basename or "CTTOUGED" in basename
            ):
                continue
            import re as regex
            references = regex.findall(
                rb"<init_from>(.*?)</init_from>", source.read(name), flags=regex.S
            )
            for raw in references:
                reference = raw.decode("utf-8", "replace").strip()
                normalized = normalize_texture_reference(reference)
                matches = by_basename.get(normalized.lower(), [])
                if len(matches) != 1:
                    raise ValueError(f"{name}: {reference!r} resolved to {len(matches)} archive DDS files")
                archive_path, size = matches[0]
                package_path = package_dds.get(normalized.lower())
                if not package_path:
                    raise ValueError(f"{name}: resolved texture is not in resource ZIP: {normalized}")
                rows.append((
                    PurePosixPath(name).name, reference, normalized,
                    archive_path, size, package_path
                ))
                unique_textures.add(archive_path)

    with open(args.output, "w", newline="", encoding="utf-8") as handle:
        writer = csv.writer(handle)
        writer.writerow((
            "source_dae", "collada_init_from_reference", "normalized_texture_filename",
            "original_archive_path", "archive_bytes", "current_package_path"
        ))
        writer.writerows(rows)

    print(f"DAE texture reference occurrences: {len(rows)}")
    print(f"Distinct source reference strings: {len({row[1] for row in rows})}")
    print(f"Unique physical DDS files: {len(unique_textures)}")
    print(f"Unique DDS bytes: {sum(archive[p] for p in unique_textures)}")
    print(f"Output: {args.output}")


if __name__ == "__main__":
    main()
