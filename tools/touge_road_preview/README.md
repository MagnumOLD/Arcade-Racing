# TNDRIFTC Touge road candidate

This candidate preview uses the two recovered road meshes:
- `RD_TNDRIFTC_TOUGE_01.dae`
- `RD_TNDRIFTC_TOUGE_02.dae`

Both are placed at the `TNDRIFTC` zone centre from `main/MissionGroup/items.level.json`, converted from source Z-up to Godot Y-up: (4094.00391, 683.429138, -8444.29199).

The two road meshes contain 10,124 and 16,936 triangles respectively. Their source DAE files declare meter units and Z_UP. Their presence and the zone name make this a strong route candidate, but the shared zone-centre translation is still provisional: the source JSON does not contain explicit transforms for these road meshes. Do not treat this scene as a confirmed final track.
