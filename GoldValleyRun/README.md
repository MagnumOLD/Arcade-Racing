# Gold Valley Run — Arcade-Racing staging

This folder contains the Arcade-Racing-side scene scaffolding for the supplied Gold Valley Run resource project.

## Expected source assets

The original Godot resource project must be staged at:

`GoldValleyRun/SourceProject/`

It must include `project.godot`, `godot_glb/`, `textures/`, `tools/GenerateCollision.gd` and the supplied audit reports.

The environment and collision-preview scenes reference those assets directly; they do not contain duplicate GLB files.

## Preview

After staging the source project and allowing Godot 4.8 to import the GLBs, open:

- `GoldValleyRun/GoldValleyPreviewStage.tscn` — visual environment.
- `GoldValleyRun/GoldValleyCollisionPreview.tscn` — source collision mesh inspection.

## Generate game collision

Open `tools/build_gold_valley_collision.gd` in the Godot Script Editor and run **File → Run**.

The script writes `GoldValleyRun/GoldValleyCollisionBody.tscn` with:

- Root body name `RoadSurface_StaticBody`, matching the current race loader and physics smoke test.
- Collision layer 1, matching the vehicle wheel-ray mask.
- One concave shape per source collision mesh.
- Back-face collision enabled on every generated shape.
- The first shape named `CollisionShape`, matching the current race loader's lookup.

The generated scene has not yet been executed in Godot 4.8. The route centreline and RaceStart/RaceFinish positions are also not yet established, so this is not yet a playable race scene.

See `docs/resources/gold_valley_run_integration_audit.md` for the verified asset inventory, compatibility findings and remaining validation requirements.
