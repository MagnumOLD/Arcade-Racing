extends SceneTree

const SCENE_PATH := "res://CTTOUGED_candidate.tscn"
const OUTPUT_DIR := "/tmp/cttouged-test/reports"

func _initialize() -> void:
    call_deferred("_render_previews")

func _render_previews() -> void:
    var scene_resource := load(SCENE_PATH) as PackedScene
    if scene_resource == null:
        push_error("Could not load preview scene: " + SCENE_PATH)
        quit(1)
        return

    var scene := scene_resource.instantiate()
    root.add_child(scene)
    root.size = Vector2i(1600, 900)

    var camera := scene.find_child("Preview_Camera", true, false) as Camera3D
    if camera == null:
        push_error("Preview_Camera was not found in candidate scene")
        quit(1)
        return

    var center := Vector3(-3210.0, 580.0, -12305.0)
    camera.projection = Camera3D.PROJECTION_PERSPECTIVE
    camera.fov = 55.0
    camera.position = center + Vector3(1100.0, 900.0, 1100.0)
    camera.far = 8000.0
    camera.look_at(center, Vector3.UP)
    camera.make_current()

    await process_frame
    await process_frame
    await RenderingServer.frame_post_draw
    var perspective := root.get_texture().get_image()
    var perspective_error := perspective.save_png(OUTPUT_DIR + "/canyon03-preview-perspective.png")
    if perspective_error != OK:
        push_error("Could not save perspective preview: " + error_string(perspective_error))
        quit(1)
        return

    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = 1900.0
    camera.position = center + Vector3(0.0, 2400.0, 0.0)
    camera.far = 6000.0
    camera.look_at(center, Vector3(0.0, 0.0, -1.0))
    camera.make_current()

    await process_frame
    await process_frame
    await RenderingServer.frame_post_draw
    var top_down := root.get_texture().get_image()
    var top_down_error := top_down.save_png(OUTPUT_DIR + "/canyon03-preview-topdown.png")
    if top_down_error != OK:
        push_error("Could not save top-down preview: " + error_string(top_down_error))
        quit(1)
        return

    var road_center := Vector3(-3223.642, 547.506, -12335.855)
    camera.projection = Camera3D.PROJECTION_PERSPECTIVE
    camera.fov = 65.0
    camera.position = road_center + Vector3(140.0, 90.0, 160.0)
    camera.far = 2500.0
    camera.look_at(road_center, Vector3.UP)
    camera.make_current()

    await process_frame
    await process_frame
    await RenderingServer.frame_post_draw
    var road_level := root.get_texture().get_image()
    var road_level_error := road_level.save_png(OUTPUT_DIR + "/canyon03-preview-road-level.png")
    if road_level_error != OK:
        push_error("Could not save road-level preview: " + error_string(road_level_error))
        quit(1)
        return

    print("CANYON03_PREVIEWS_SAVED")
    quit(0)
