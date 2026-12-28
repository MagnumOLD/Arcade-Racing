# Gold Valley Run — Arcade-Racing integration

The source resource project is stored under `GoldValleyRun/SourceProject/`. Its original project settings are preserved as `project.goldvalley.godot`: a nested `project.godot` makes Godot skip the entire directory while scanning the Arcade-Racing root project.

## Preview

Open the main `Arcade Racing` project in Godot 4.8, allow the import to finish, then open:

- `GoldValleyRun/GoldValleyPreviewStage.tscn` — placed canyon environment with preview lighting and camera.
- `GoldValleyRun/GoldValleyCollisionPreview.tscn` — source collision mesh shown visually for inspection.

The environment preview instantiates 13 YMAP environment placements and imports 108 visual mesh instances. The two missing base-game billboard structures and two promotional overlays are intentionally not part of the canyon environment.

## Generated physics collision

`GoldValleyRun/GoldValleyCollisionBody.tscn` is generated from `SourceProject/godot_glb/gvr_collision.glb` and validated in Godot 4.8.

- Root: `RoadSurface_StaticBody`.
- Collision layer: 1.
- 22 `ConcavePolygonShape3D` children.
- Back-face collision enabled on every shape.
- First child: `CollisionShape`, matching the current race loader contract.

To regenerate it manually, run `tools/build_gold_valley_collision.gd` from the Godot Script Editor (**File → Run**). The automated workflow also regenerates and commits the scene after successful validation.

## Current limitations

This is not yet a playable race. The ordered drivable-road centreline, validated NFS Carbon scale, start/finish transforms, vehicle spawn, checkpoint route and full-drive physics test are not yet established. The collision scene has passed import and serialization checks, but it has not yet passed a moving-vehicle test.

Canyon03 remains untouched and remains the active race route until Gold Valley Run passes the complete gameplay tests.

See `docs/resources/gold_valley_run_integration_audit.md` and `GoldValleyGeometryInventory.json` for current findings.
