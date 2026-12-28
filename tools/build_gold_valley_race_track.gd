extends SceneTree

const ENVIRONMENT_SCENE := "res://GoldValleyRun/GoldValleyEnvironment.tscn"
const COLLISION_SCENE := "res://GoldValleyRun/GoldValleyCollisionBody.tscn"
const ROUTE_SCENE := "res://GoldValleyRun/GoldValleyRoute.tscn"
const OUTPUT_SCENE := "res://GoldValleyRun/GoldValleyRaceTrack.tscn"

func _initialize() -> void:
    call_deferred("_run")

func _run() -> void:
    var root_node := Node3D.new()
    root_node.name = "GoldValleyRun"

    var environment_packed := load(ENVIRONMENT_SCENE) as PackedScene
    var collision_packed := load(COLLISION_SCENE) as PackedScene
    var route_packed := load(ROUTE_SCENE) as PackedScene
    if environment_packed == null or collision_packed == null or route_packed == null:
        root_node.free()
        _fail("Could not load environment, collision or route source scene.")
        return

    var environment_instance := environment_packed.instantiate()
    environment_instance.name = "GoldValleyEnvironment"
    root_node.add_child(environment_instance)
    environment_instance.owner = root_node

    var collision_instance := collision_packed.instantiate()
    collision_instance.name = "RoadSurface_StaticBody"
    root_node.add_child(collision_instance)
    collision_instance.owner = root_node

    var route_instance := route_packed.instantiate()
    for child in route_instance.get_children().duplicate():
        route_instance.remove_child(child)
        child.owner = null
        root_node.add_child(child)
        _set_owner_recursive(child, root_node)
    route_instance.free()

    var road_body := root_node.get_node_or_null("RoadSurface_StaticBody") as StaticBody3D
    var markers := root_node.get_node_or_null("Route_Markers") as Node3D
    var path := root_node.get_node_or_null("RoadCenterline") as Path3D
    if road_body == null or markers == null or path == null:
        root_node.free()
        _fail("Composite track is missing the road body, route markers or centreline.")
        return
    if road_body.get_child_count() != 22:
        root_node.free()
        _fail("Composite track expected 22 collision shapes, got %d." % road_body.get_child_count())
        return
    if markers.get_node_or_null("RaceStart") == null or markers.get_node_or_null("RaceFinish") == null:
        root_node.free()
        _fail("Composite track is missing RaceStart or RaceFinish.")
        return

    var packed := PackedScene.new()
    var pack_error := packed.pack(root_node)
    if pack_error != OK:
        root_node.free()
        _fail("Could not pack composite track: %s" % pack_error)
        return
    var save_error := ResourceSaver.save(packed, OUTPUT_SCENE)
    if save_error != OK:
        root_node.free()
        _fail("Could not save composite track: %s" % save_error)
        return

    print("GOLD_VALLEY_RACE_TRACK_BUILD_PASS")
    print("GOLD_VALLEY_RACE_TRACK_ROOT=%s" % root_node.name)
    print("GOLD_VALLEY_RACE_TRACK_COLLISION_SHAPES=%d" % road_body.get_child_count())
    print("GOLD_VALLEY_RACE_TRACK_ROUTE_MARKERS=%d" % markers.get_child_count())
    print("GOLD_VALLEY_RACE_TRACK_PATH=%s" % OUTPUT_SCENE)
    root_node.free()
    quit(0)

func _set_owner_recursive(node: Node, owner_node: Node) -> void:
    node.owner = owner_node
    for child in node.get_children():
        _set_owner_recursive(child, owner_node)

func _fail(message: String) -> void:
    push_error(message)
    print("GOLD_VALLEY_RACE_TRACK_BUILD_FAIL")
    quit(1)
