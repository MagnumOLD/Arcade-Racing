# Gold Valley Run — staging status

**Date:** 2026-12-28  
**Repository:** `MagnumOLD/Arcade-Racing`  
**Branch:** `resource-preparation`  
**Branch:** `resource-preparation` (the report is maintained on this branch).

## Source package verified

The downloaded GitHub Actions artifact is `gold-valley-run`, artifact ID `18034494504`, from run `52262062281` in `MagnumOLD/cs-memories-gadot`.

- Downloaded ZIP size: 72,403,795 bytes.
- Downloaded ZIP SHA-256: `f955cbedcd2716a096926ead1947cd057c8a4aeae567e3389ac48a8b390cb57d`.
- The archive contains two nested ZIP layers; the inner password-protected layer accepts password `123`.
- Final Godot source ZIP SHA-256: `83b9bb83875ffa77d4f4b2871a46075c5ade7520acc86bee6b0391fba7c16040`.
- Extracted source project: 126 files, approximately 116 MiB.

## Static source validation

- 14 visual GLB files and 1 collision GLB.
- 94 PNG textures; all pass image-integrity checks.
- 110 visual mesh objects, 1,856,633 vertices and 637,907 triangles.
- 95 material records referencing 94 embedded diffuse images.
- All visual meshes have UV0, normals and embedded diffuse textures.
- Terrain: 21 meshes, 174,477 vertices and 58,159 triangles.
- Collision: 22 meshes, 126,668 vertices and 168,355 triangles.
- Collision and terrain bounds match within approximately 0.0051 source units.
- Seven degenerate collision triangles were reported; no non-finite collision vertices were reported.
- All three source TSCN files resolve their external resources within the extracted source project.

The source package is a resource-preview project, not a finished playable race. It contains no vehicle, race logic, ordered road centreline, start/finish markers or validated NFS Carbon scale.

## Current repository state

The staging scenes under `GoldValleyRun/` reference:

`res://GoldValleyRun/SourceProject/godot_glb/...`

However, `GoldValleyRun/SourceProject/` is not present in the repository tree yet. Therefore those scenes cannot be considered runnable in the Arcade-Racing project at this point.

The collision builder at `tools/build_gold_valley_collision.gd` currently targets the game-facing contract:
- Root body: `RoadSurface_StaticBody`.
- Collision layer: 1.
- First shape: `CollisionShape`.
- Back-face collision enabled for generated concave shapes.
- Expected source mesh count: 22.

The builder has not yet been executed by Godot 4.8 against the staged source assets.

## CI status and limitation

GitHub Actions run `52266168707` completed successfully for commit `cfed1437524008cc0435f6bb6d78fa5251f8f205`. It imported the current root project and launched the existing main scene. It did **not** import or run Gold Valley Run because the binary source assets are not in the repository.

The earlier successful run `52264601975` tested commit `a56a6e79c47696eef17c4c6ee947d5ed17fd293a`, not the later documentation-only commit `4071dc46493cd2ceb1d1af256e3d10d8031ed21c`.

The archive has been downloaded and statically audited in the working environment, but the available GitHub write path in this session has not transferred the 116 MiB binary source project into the repository. No claim of successful in-project Godot import or playable driving test is made.

## Remaining work

1. Transfer the verified `GoldValleyGodotProject` directory into `GoldValleyRun/SourceProject/`.
2. Run Godot 4.8 editor import against the Arcade-Racing root project.
3. Open the Gold Valley visual and collision preview scenes.
4. Execute the collision builder and verify all 22 shapes in Godot.
5. Trace the drivable road centreline from source geometry and validate its direction and length against NFS Carbon references.
6. Only then add start/finish markers, integrate the race scene and run vehicle physics tests.
7. Keep Canyon03 intact until Gold Valley Run passes the complete gameplay test suite.
