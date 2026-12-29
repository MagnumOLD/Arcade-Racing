# Final Windows build validation — 2026-12-27

Status: automated technical plan completed. Final Windows x64 export and exported-runtime self-test passed.

## Source and branch

- Repository: MagnumOLD/Arcade-Racing
- Working branch: resource-preparation
- Build commit: 35b8d02dc0c8ce92b4486464f9a11c54ca2384df
- GitHub Actions run: https://github.com/MagnumOLD/Arcade-Racing/actions/runs/52156320037
- Candidate integration run: https://github.com/MagnumOLD/Arcade-Racing/actions/runs/52155862181
- Main branch was not changed; its head remains dbcd5c87092028cfdc23b04b2e9398242cccd9e2.

## Automated checks

All checks below passed:

- Godot 4.8 resource import, including all recovered Canyon_03 COLLADA groups and 128 normalized DDS textures.
- Main menu startup.
- Vehicle physics smoke test.
- Gameplay startup test: both vehicles, camera, HUD, audio, pause/resume, finish trigger and race timer.
- Canyon_03 candidate validation: five instantiated groups, 5,024 environment meshes, all 11 large TN asset families, bridge, Tunnel A, Tunnel B and waterfall.
- Current scene content: 609 JSON props and 137 point lights.
- Collision setup: 464 CollisionShape3D / StaticBody3D pairs; three combined TN/XWs/XWu environment collision shapes with 173,904 triangles; road remains the sole drivable layer-1 surface.
- Road surface coverage: 149/149 route markers, no misses.
- Visible mesh count in the packed candidate: 5,634.

## Windows exported-runtime result

The Windows x64 executable was launched headlessly with the exported-runtime self-test. Both vehicles spawned on the road, and all four wheels contacted the road collider.

| Check | RX-7 | Challenger |
|---|---:|---:|
| Wheel contacts | 4/4 | 4/4 |
| Road collider found | Yes | Yes |
| Road collision layer | 1 | 1 |
| Backface collision | Enabled | Enabled |
| Spawn height error | 0.313 m | 0.240 m |
| Vertical speed at check | 0.064 m/s | 0.087 m/s |

Final runtime marker: ARCADE_RACING_EXPORTED_RUNTIME_SELF_TEST_RESULT=PASS.

Non-fatal shutdown warning: Godot reported two ObjectDB instances leaked at process exit. This did not affect the runtime self-test result.

## Deliverables

- Windows executable artifact: arcade-racing-windows-x64 (artifact ID 17995161521; ZIP size 100,163,048 bytes; contains Arcade Racing.exe, 189,919,768 bytes).
- Complete Godot project artifact: arcade-racing-godot48-project (artifact ID 17994803043; 75,326,792 bytes).
- Windows runtime diagnostics: arcade-racing-windows-runtime-test (artifact ID 17995121574).
- Canyon_03 candidate artifact: nfsc-canyon-route-godot-candidate (artifact ID 17994147350).

The Windows executable is also available as a direct extracted EXE from the conversation download area.

## Manual verification still required

The long automated full-route drive test was intentionally not added, as requested. The remaining user-side checks are a complete manual route drive and visual inspection of the restored environment and NFS Carbon-style chase camera in the Windows build.
