# Resource preparation — toolchain and integrity check

Date: 2026-12-26. Branch: `resource-preparation`.

## Runtime availability in this work session

The local execution container has Python 3.13, NumPy, Trimesh and Pillow, but no Blender, Godot 4.8, or `bpy` module. The CI toolchain is now provisioned and validated in GitHub Actions: Blender 4.5.13 LTS and MaxDrop 1.3.0 both run on an isolated Ubuntu runner. The remaining limitation is that the vehicle source archives are held in the local working session and are not yet available to that runner for the model-specific import jobs.

Consequences:
- archive integrity and static geometry checks can be performed here;
- Blender automation scripts can be prepared and syntax-checked;
- actual Blender/MaxDrop import and Godot runtime import must not be reported as completed until run in an environment containing those applications.

## Verified input packages

The following local packages passed ZIP CRC validation (`ZipFile.testzip() == None`):

| Package | Size | Members | SHA-256 |
|---|---:|---:|---|
| Prepared vehicles stage 2 | 4,802,671 bytes | 50 | `ca8a863e30f5a745ae84d44b31107ae625ed2e3dc121a2da2b2674e75d5e06df` |
| Challenger MaxDrop test pack | 1,879,176 bytes | 34 | `0ad5e7d943044c88cb82dc94cbfeb0ec5f4c1243e32390ca068b8798291aff7f` |
| Canyon audit results | 641,021 bytes | 9 | `7f4c1f378057a8e9b04606bec5c47277ecdf9bb4189b2812dede0ccc67e1b9c1` |

The Challenger test pack contains `CHALLENGERN.max` (2,084,352 bytes), `CHALLENGERN.3ds` (513,916 bytes), and all 30 TGA files from the recovered vehicle archive.

## RX-7 GLB static validation

The actual `RX7_pivoted.glb` from the stage-2 package was reopened with Trimesh:

- 164 mesh geometries and 164 geometry nodes;
- 39,536 triangles;
- 118,608 exported triangle-corner vertices;
- bounds: 1.910095 × 1.230000 × 4.287777 m;
- four wheel pivot nodes `t01`–`t04` present;
- all four wheel mesh local-bounds centres are within approximately 0.036 mm of their node origins;
- **zero geometry objects have UV coordinates**.

The zero-UV finding is expected from the source audit. The GLB is a geometry/pivot deliverable, not yet a textured vehicle. It has not yet been imported into Godot; the canyon import validation is separate and does not include this local GLB.

## Blender automation added

Two repeatable scripts are now in `tools/`:

### `unwrap_rx7_blender.py`

Uses Blender's built-in Smart UV Project on all RX-7 mesh objects in multi-object edit mode. It is designed to create a single packed first-pass atlas while preserving object names, geometry topology, transforms and wheel origins. It writes a JSON report and exports a new GLB.

The result is only a first-pass unwrap. Seams, distortion, texel density and texture painting still need visual review; do not overwrite the source GLB.

### `import_challenger_maxdrop.py`

Calls the MaxDrop operator in Blender, requests automatic scene units, UVs and materials, keeps supported modifiers, captures the MaxDrop report, checks expected four wheel node names and exports a diagnostic GLB plus JSON report.

It does not fabricate missing parts or assign guessed textures. A successful script exit is not enough by itself: compare the report with the MAX metadata and visually inspect the scene.

## MaxDrop compatibility finding

MaxDrop 1.3.0 requires Blender 4.2 or newer and explicitly provides a text-encoding option for files saved by 3ds Max 2012 or older. Its documented import includes Editable Mesh/Poly geometry, material IDs, UV channels, smoothing groups, instances, hierarchy, scene units and Standard/Physical/Multi/Sub-Object materials.

This makes the 3ds Max 7.0 file a reasonable test candidate, but it does not guarantee that every node, modifier or texture map in this specific scene will import. The official MaxDrop page labels 1.3.0 as stable but incomplete and documents unsupported modifiers/maps. The import report is therefore a required acceptance artifact.

Source: https://jsiovn.github.io/maxdrop/

## Canyon status remains unchanged

The integrity check does not resolve the canyon placement problem. The 38 CTTOUGEA/CTTOUGED DAE candidates still have no matching placement transforms in the four broad Palmont placement groups. The 2,097 broad Palmont road/terrain references are not a canyon-only list. Do not mark the canyon reconstructed.

## Next acceptance gates

1. Run `unwrap_rx7_blender.py` with Blender 4.2+; inspect the UV atlas and verify geometry/pivots unchanged.
2. Run `import_challenger_maxdrop.py` against the supplied MAX and retain its MaxDrop Report; compare four wheel nodes, counts, transforms, UVs and material maps.
3. Import both outputs into Godot 4.8 and validate scene hierarchy, scale, materials and wheel pivots.
4. Only then mark either vehicle as engine-validated.


## Blender 4.5 / MaxDrop 1.3.0 smoke test

GitHub Actions run 51978492660 completed successfully using official Blender 4.5.13 LTS and MaxDrop 1.3.0 source tag:
- Blender Smart UV Project on a disposable mesh: PASS (24 UV loop entries);
- Blender glTF export/import round-trip: PASS;
- MaxDrop module registration: PASS;
- MaxDrop `import_scene.maxdrop` operator and required import properties: PASS.

This confirms the toolchain and the API used by the two Blender scripts. It does **not** yet confirm RX-7 unwrap or import of the specific Challenger Max 7.0 scene. Those require the corresponding binary inputs to be accessible to the CI runner.


## Extended Blender / MaxDrop validation

GitHub Actions run 51979886006 passed after extending the smoke test:
- The actual `unwrap_rx7_blender.py` script was executed on a disposable pivoted vehicle GLB containing a body and four named wheel nodes. It produced UVs for all 5 mesh objects and preserved the geometry topology, all object transforms and the four wheel pivot nodes.
- MaxDrop's official `tests/smoke_import.py` was run against six representative fixtures: `editable_mesh.max`, `multi_uv.max`, `instances.max`, `units_mm.max`, `hierarchy.max`, and `texmap_rules.max`. The suite ended with `IMPORT PASSED`.
- Imported fixture coverage included standard editable mesh, multi-UV, instances, unit scaling, hierarchy and multi-material/texture-map conversion.

This verifies the RX-7 unwrap pipeline logic and MaxDrop 1.3.0 against representative fixtures. It still does not process the user's actual RX-7 GLB or the specific `CHALLENGERN.max` scene. The local vehicle archives have not been transferred to the runner, so those two model-specific jobs remain outstanding.


## 3DS material opacity regression and toolchain CI (2026-12-27)

The prepared vehicle archives were rechecked after being materialized into the working session. This exposed stale OBJ/MTL outputs: Challenger's 56 MTL materials still had `d 0.000000`, despite the earlier audit text describing the intended transparency inversion. The converter had also not been committed as a repository file.

Corrective work:
- Added `tools/3ds_to_obj.py` to the branch. It now interprets 3DS `MAT_TRANSPARENCY` as transparency and writes Wavefront MTL `d = 1 - transparency`.
- Added `tools/test_3ds_to_obj_transparency.py` with integer and float chunk regression cases.
- Added the test to the Blender/MaxDrop GitHub Actions workflow.
- Reprocessed the supplied Challenger 3DS fallback. Verified 38 objects, 12,764 source vertices, 17,452 faces, 12,764 UV entries and 56 materials; all 56 resulting MTL values are `d 1.000000`.
- Corrected the working-copy RX-7 MTL values by inversion. The original RX-7 3DS was not present in the materialized source package, so that correction is not independently re-parsed against source chunks.
- Generated a separate corrected working archive; original source archives were left unchanged.

GitHub Actions run 52012533006 completed successfully. The new transparency regression step passed, as did the existing Blender 4.5.13, glTF round-trip, synthetic RX-7 unwrap pipeline, and MaxDrop 1.3.0 fixture checks. This is still a toolchain/regression result, not a run on the actual vehicle files.

The remaining transfer issue is unchanged: the materialized files are local to the ChatGPT work session and the available GitHub connection exposes repository reads/writes and workflow-run inspection, but no binary upload or workflow-dispatch input mechanism. Therefore the actual RX-7 GLB unwrap and actual Challenger MAX import cannot yet be run in Actions. Do not mark those model-specific tasks complete.


## Box transfer package verification (2026-12-27)

The consolidated source package `Arcade-Racing-Box-transfer-package.zip` was uploaded to the connected Box account (13,956,232 bytes; Box file ID `2681378243207`). Box metadata confirms an open shared link with effective permission `can_download` and no password requirement.

The package was then downloaded through the Box connector into the working session and verified locally:
- ZIP integrity test passed with no corrupt members.
- The archive contains the five expected source assets plus `SHA256SUMS.txt`.
- All five source assets matched their recorded SHA-256 digests and byte sizes.
- Package SHA-256: `bac1509a875bebf29cf4a5e2890cdcc4a0f4e64be787c464895f164f3a11e47d`.

A dedicated GitHub Actions workflow was added on `resource-preparation` to test runner-side retrieval. The first run (52015957914) failed because Box's static download URL returned HTTP 403. A second attempt (52016018473) tested alternate routes: the static URL still returned 403, the shared page returned HTTP 200 but not a ZIP payload, and the Box content API returned HTTP 401 without OAuth credentials. Thus Box-to-session transfer and package integrity are verified, but anonymous Box-to-GitHub-runner transfer is not. Keep actual vehicle import/unwrap jobs blocked until a supported authenticated transfer route is configured; do not treat the CI download as complete.


## Authenticated Box transfer and actual vehicle processing (2026-12-27)

Предыдущее ограничение передачи бинарных файлов в GitHub Actions снято. После настройки временного Box Developer Token в repository secret BOX_ACCESS_TOKEN workflow run 52019830997 успешно скачал unified package из Box через authenticated API, проверил ZIP и SHA256 всех пяти исходных файлов и сохранил package как GitHub Actions artifact. Токен хранится только в GitHub secret; в репозиторий и чат он не записывался.

Затем выполнен реальный processing job 52030123872 на пользовательских исходниках:
- RX-7: реальная UV-развёртка 164 mesh objects; geometry/transforms/pivots сохранены; UV без degenerate triangles; GLB прошёл Godot 4.8 import/runtime validation.
- Challenger: реальный CHALLENGERN.max импортирован через MaxDrop 1.3.0; 48 mesh objects, все UV, четыре колеса и тормозные элементы; вручную восстановлены 18 semantic materials и 52 slots, 19 texture images встроены в GLB; GLB прошёл Godot 4.8 validation.
- Godot 4.8 подтвердил RX-7: 164 MeshInstance3D / 164 surfaces / 164 materials; Challenger: 48 MeshInstance3D / 52 surfaces / 18 materials / 16 textured materials; wheel nodes присутствуют на обеих моделях.

Artifacts run 52030123872:
- artifact ID: 17944610051;
- name: arcade-racing-vehicle-models-godot-validated;
- ZIP size: 5,461,706 bytes;
- SHA-256: `29b8be012e1334f001b42c25c776f392feeee8ae8a7264e373f8bb1c903e66ca`.

Внутри находятся RX7_pivoted_rebuilt.glb, RX7_uv_firstpass.glb, CHALLENGERN_maxdrop_diagnostic.glb и validation logs. Этот artifact заменяет прежние заметки о том, что фактические модели не были переданы CI runner. Source archives в Box не изменялись. Все проектные изменения остаются в resource-preparation; main branch восстановлена к исходному HEAD `dbcd5c87092028cfdc23b04b2e9398242cccd9e2`.

## Canyon route recovery — следующий отдельный gate

Новый workflow восстанавливает 40 кандидатных canyon/touge DAE meshes, все связанные DDS references и JSON из полного NFSC archive. Первые extraction steps успешно извлекли 40 DAE и нормализовали 113 DDS references; structural audit потребовал установки NumPy на runner, это исправлено. До завершения audit и проверки исходных transforms нельзя считать canyon route восстановленным. Зоны CTTOUGEA/CTTOUGED/TNDRIFTC в JSON дают event anchors, но сами по себе не доказывают transforms каждого DAE asset.
