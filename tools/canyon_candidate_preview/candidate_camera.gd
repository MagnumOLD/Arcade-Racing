extends Node3D

@export var zone_center: Vector3 = Vector3.ZERO

func _ready() -> void:
    var camera := Camera3D.new()
    camera.name = "CandidatePreviewCamera"
    add_child(camera)
    camera.position = zone_center + Vector3(0.0, 1700.0, 1700.0)
    camera.far = 6000.0
    camera.look_at(zone_center, Vector3.UP)
    camera.current = true

    var light := DirectionalLight3D.new()
    light.name = "PreviewSun"
    light.rotation_degrees = Vector3(-55.0, -25.0, 0.0)
    light.shadow_enabled = true
    add_child(light)
