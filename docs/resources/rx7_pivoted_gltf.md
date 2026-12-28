# Mazda RX-7 FD3S — pivot-preserving glTF

Date: 2026-12-26.

## Output

A new `RX7_pivoted.glb` was generated from the audited OBJ and pivot manifest. It contains 164 separate geometry nodes and preserves all 164 source object pivots. The wheel nodes are `t01`, `t02`, `t03`, `t04`; each node origin is the corresponding verified wheel centre.

## Coordinate conversion

- Source units: millimetres.
- Output units: metres (scale 0.001).
- Source axes: X width, Y length (front at lower Y), Z up.
- Output axes: X right, Y up, -Z forward, matching Godot/glTF conventions.
- Each object's assembled source vertices are translated into pivot-local space; the original pivot becomes the glTF node translation.
- Original per-corner normals are retained by splitting vertices at normal boundaries.
- MTL diffuse colours are kept as provisional per-face colours.

## Round-trip validation

The GLB was reopened with Trimesh after export:
- 164 geometry nodes;
- 39,536 triangles;
- bounds approximately 1.9101 × 1.2300 × 4.2878 m;
- four wheel pivot nodes survived;
- each wheel mesh's local bounds centre is within approximately 0.036 mm of its pivot origin;
- the `t01` node translation matches the audited source pivot.

These extents agree with the RX-7 source geometry and published dimensions. The wheelbase remains 2.425 m and track between wheel pivot centres remains approximately 1.500 m.

## Limitations

- Source RX-7 has no UV coordinates. The GLB has no UVs and no textures.
- MTL colours are provisional; opacity is not reconstructed because source material dissolve values are not trusted as final glass settings.
- Godot 4.8 import and in-engine wheel animation have not yet been tested.
- This is a geometry/pivot preparation asset, not a finished textured car.

## Rebuild

Requires Python 3, NumPy and Trimesh:

```bash
python tools/build_rx7_pivoted_gltf.py \
  --obj RX7.obj \
  --mtl RX7.mtl \
  --pivot-manifest rx7_pivot_manifest.csv \
  --output RX7_pivoted.glb
```

See also [rx7_pivot_audit.md](rx7_pivot_audit.md) for the source matrix/pivot interpretation.
