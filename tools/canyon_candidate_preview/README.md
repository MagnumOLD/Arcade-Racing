# Canyon Touge — Godot 4.8 candidate road preview

Copy these three files into the root of the extracted `nfsc-canyon-touge` Godot project:

- `candidate_camera.gd`
- `CTTOUGEA_roads_candidate.tscn`
- `CTTOUGED_road_candidate.tscn`

The scenes instantiate the road meshes at their corresponding mission-zone centres, converting source Z-up positions to Godot Y-up as (X, Z, -Y).

These translations are candidates only, not verified original transforms. The scenes are road-only previews, not a complete canyon route. CTTOUGEA's two road meshes are shown together to inspect their relative geometry; overlap and continuity remain unverified.
