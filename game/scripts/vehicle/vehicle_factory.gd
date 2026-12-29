class_name VehicleFactory
extends RefCounted

const VEHICLES := {
    &"rx7_fd3s": {
        "config": "res://game/resources/vehicles/rx7_fd3s.tres",
        "model": "res://assets/vehicles/mazda_rx7/RX7.glb",
    },
    &"challenger_concept": {
        "config": "res://game/resources/vehicles/challenger_concept.tres",
        "model": "res://assets/vehicles/dodge_challenger/Challenger.glb",
    },
}


static func create_vehicle(vehicle_id: StringName, player_controlled: bool = true) -> VehicleController:
    if not VEHICLES.has(vehicle_id):
        push_error("Unknown vehicle id: " + String(vehicle_id))
        return null

    var paths: Dictionary = VEHICLES[vehicle_id]
    var config_resource := load(String(paths["config"])) as VehicleConfig
    var model_resource := load(String(paths["model"])) as PackedScene
    if config_resource == null:
        push_error("Vehicle config could not be loaded: " + String(paths["config"]))
        return null
    if model_resource == null:
        push_error("Vehicle model could not be loaded: " + String(paths["model"]))
        return null

    var vehicle := VehicleController.new()
    vehicle.name = String(config_resource.vehicle_id)
    vehicle.config = config_resource.duplicate(true) as VehicleConfig
    vehicle.default_config = config_resource.duplicate(true) as VehicleConfig
    vehicle.model_scene = model_resource
    vehicle.input_enabled = player_controlled
    return vehicle


static func vehicle_ids() -> Array[StringName]:
    return [&"rx7_fd3s", &"challenger_concept"]


static func vehicle_model_path(vehicle_id: StringName) -> String:
    if not VEHICLES.has(vehicle_id):
        return ""
    return String(VEHICLES[vehicle_id]["model"])


static func vehicle_display_name(vehicle_id: StringName) -> String:
    if not VEHICLES.has(vehicle_id):
        return String(vehicle_id)
    var config_resource := load(String(VEHICLES[vehicle_id]["config"])) as VehicleConfig
    return config_resource.display_name if config_resource != null else String(vehicle_id)
