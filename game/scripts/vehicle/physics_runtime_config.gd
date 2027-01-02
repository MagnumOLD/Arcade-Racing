class_name PhysicsRuntimeConfig
extends RefCounted

const DEFAULT_GRAVITY: float = 9.8
const DEFAULT_SURFACE_GRIP: float = 1.0
const DEFAULT_AIR_DENSITY: float = 1.0

static var gravity_mps2: float = DEFAULT_GRAVITY
static var surface_grip_multiplier: float = DEFAULT_SURFACE_GRIP
static var air_density_multiplier: float = DEFAULT_AIR_DENSITY


static func set_world_parameter(parameter: String, value: float) -> void:
    match parameter:
        "gravity_mps2":
            gravity_mps2 = clampf(value, 4.0, 15.0)
        "surface_grip_multiplier":
            surface_grip_multiplier = clampf(value, 0.5, 1.5)
        "air_density_multiplier":
            air_density_multiplier = clampf(value, 0.5, 1.5)


static func get_world_values() -> Dictionary:
    return {
        "gravity_mps2": gravity_mps2,
        "surface_grip_multiplier": surface_grip_multiplier,
        "air_density_multiplier": air_density_multiplier,
    }


static func apply_world_values(values: Dictionary) -> void:
    set_world_parameter("gravity_mps2", float(values.get("gravity_mps2", DEFAULT_GRAVITY)))
    set_world_parameter("surface_grip_multiplier", float(values.get("surface_grip_multiplier", DEFAULT_SURFACE_GRIP)))
    set_world_parameter("air_density_multiplier", float(values.get("air_density_multiplier", DEFAULT_AIR_DENSITY)))


static func reset_defaults() -> void:
    gravity_mps2 = DEFAULT_GRAVITY
    surface_grip_multiplier = DEFAULT_SURFACE_GRIP
    air_density_multiplier = DEFAULT_AIR_DENSITY


static func release_space() -> void:
    reset_defaults()
