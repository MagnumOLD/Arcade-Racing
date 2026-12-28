# Gold Valley Run — current staging status

**Updated:** 2026-12-28  
**Repository:** `MagnumOLD/Arcade-Racing`  
**Branch:** `resource-preparation`

## Source project transfer

The complete supplied Gold Valley Run Godot source project is committed under `GoldValleyRun/SourceProject/`.

- 15 GLBs (14 visual models and 1 collision model).
- 94 PNG textures.
- Source reports, material inventory, collision inventory and placement manifest.
- Original source project settings preserved as `project.goldvalley.godot`.

The nested project settings filename was changed because Godot 4.8 skips nested folders containing another `project.godot` when scanning the Arcade-Racing root. With that file renamed, the root project successfully imports the Gold Valley GLBs.

## Godot 4.8 validation

Dedicated workflow run [52271809887](https://github.com/MagnumOLD/Arcade-Racing/actions/runs/52271809887) completed successfully.

- Root Arcade-Racing project import: PASS.
- Gold Valley environment scene load: PASS.
- Environment placements: 13.
- Visual mesh instances in placed environment: 108.
- Terrain mesh objects inventoried: 21.
- Visual GLB PackedScene loads: 13/13.
- Collision shapes generated: 22/22.
- Collision face vertices: 505,065 (168,355 triangles).
- Back-face collision enabled on every concave shape.
- Generated collision scene serialized and committed: `GoldValleyRun/GoldValleyCollisionBody.tscn`.
- Gold Valley preview scene headless launch: PASS.

The generated collision body matches the current Arcade-Racing contract: root `RoadSurface_StaticBody`, collision layer 1, first child `CollisionShape`.

The Godot editor process may abort with exit code 134 during headless shutdown after it has completed `Finalizing Asset Import`. The dedicated workflow tolerates only this exact known shutdown signature, checks the import log for real resource/parse errors, and then runs separate scene, collision and preview-runtime validation.

## Geometry findings

The terrain GLB consists of 21 material-separated mesh objects. The generated inventory is `GoldValleyRun/GoldValleyGeometryInventory.json`. Several meshes use pavement/concrete material families and are candidates for the drivable route, but the complete route topology has not yet been traced.

Static source audit:
- Visual geometry: 110 mesh objects, 1,856,633 vertices, 637,907 triangles.
- Terrain: 21 mesh objects, 174,477 vertices, 58,159 triangles.
- Collision: 22 mesh objects, 126,668 vertices, 168,355 triangles.
- Collision and terrain bounds agree within approximately 0.0051 source units.
- Seven degenerate collision triangles; no non-finite collision vertices.

## Not yet verified

- Correct visual appearance in the desktop renderer, including alpha/emissive behavior.
- Exact drivable road surface and continuous centreline.
- Route direction and measured length against NFS Carbon.
- Original game scale.
- Vehicle wheel contact and high-speed collision.
- Start/finish placement, checkpoints and complete race flow.
- Full drive test in Arcade-Racing.

## Safety of existing project

Canyon03 remains intact and remains the active race route. The current vehicle physics and race scene have not been changed. Gold Valley is still an imported environment plus generated static collision, not a playable replacement.

## Recent commits

- `dd9b0b4137805fbc2a9c77f488e18843cdc644a4` — source project transfer.
- `97a56c14c2435ab35a92250b4a2f09a358b45f27` — allow root project to import nested source assets.
- `e59a5c32c7c83a93e21b092b35916507f081ed2d` — generated collision scene and geometry inventory (verify branch history for the final current HEAD).
