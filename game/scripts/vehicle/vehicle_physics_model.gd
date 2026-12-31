class_name VehiclePhysicsModel
extends RefCounted

const SuspensionModel = preload("res://game/scripts/vehicle/vehicle_suspension_model.gd")
const TireModel = preload("res://game/scripts/vehicle/vehicle_tire_model.gd")
const DrivetrainModel = preload("res://game/scripts/vehicle/vehicle_drivetrain_model.gd")
const DifferentialModel = preload("res://game/scripts/vehicle/vehicle_differential_model.gd")
const BrakingModel = preload("res://game/scripts/vehicle/vehicle_braking_model.gd")

var suspension = SuspensionModel.new()
var tires = TireModel.new()
var drivetrain = DrivetrainModel.new()
var differential = DifferentialModel.new()
var braking = BrakingModel.new()

func initialize(config: VehicleConfig, body: RigidBody3D, wheel_states: Array[Dictionary]) -> void:
    suspension.initialize(body, config, wheel_states)
    drivetrain.initialize(config)

func step(state: PhysicsDirectBodyState3D, body: RigidBody3D, config: VehicleConfig, controls: Dictionary, wheel_states: Array[Dictionary], steering_angle_rad: float) -> Dictionary:
    var dt := state.step
    var basis := state.transform.basis.orthonormalized()
    var up := basis.y.normalized()
    var forward := -basis.z.normalized()
    var right := basis.x.normalized()
    var velocity := state.linear_velocity
    var forward_speed := velocity.dot(forward)
    var lateral_speed := velocity.dot(right)
    var slip_angle := atan2(lateral_speed, maxf(absf(forward_speed), 0.5))
    var throttle := clampf(float(controls.get("throttle", 0.0)), 0.0, 1.0)
    var brake_input := clampf(float(controls.get("brake", 0.0)), 0.0, 1.0)
    var handbrake := clampf(float(controls.get("handbrake", 0.0)), 0.0, 1.0)
    suspension.update(state, body, config, wheel_states, steering_angle_rad)
    var reverse := drivetrain.update_reverse(throttle, brake_input, forward_speed)
    var drive_input := brake_input if reverse else throttle
    var service_brake := 0.0 if reverse else brake_input
    var driven_omega_sum := 0.0
    var driven_count := 0
    var contacts := 0
    var total_load := 0.0
    var total_surface_load := 0.0
    for wheel in wheel_states:
        if bool(wheel.get("is_driven", false)):
            driven_omega_sum += float(wheel.get("omega", 0.0))
            driven_count += 1
        if bool(wheel.get("contact", false)):
            contacts += 1
            var load := maxf(float(wheel.get("normal_load", 0.0)), 0.0)
            total_load += load
            total_surface_load += load * float(wheel.get("surface_friction", 1.0))
    var average_omega := driven_omega_sum / maxf(float(driven_count), 1.0)
    var axle_torque := drivetrain.calculate_axle_torque(config, dt, average_omega, forward_speed, drive_input, reverse)
    var torque_split := differential.distribute_rear_torque(config, wheel_states, axle_torque)
    var wheel_force_details: Array[Dictionary] = []
    var wheel_loads: Array[float] = []
    var wheel_long_forces: Array[float] = []
    var wheel_lat_forces: Array[float] = []
    var wheel_slip_angles: Array[float] = []
    var wheel_slip_ratios: Array[float] = []
    var wheel_grip_usage: Array[float] = []
    var total_longitudinal_force := 0.0
    var total_lateral_force := 0.0
    for index in range(wheel_states.size()):
        var wheel: Dictionary = wheel_states[index]
        var drive_torque := 0.0
        if index == int(torque_split.get("left_index", -1)):
            drive_torque = float(torque_split.get("left_torque_nm", 0.0))
        elif index == int(torque_split.get("right_index", -1)):
            drive_torque = float(torque_split.get("right_torque_nm", 0.0))
        var brake_torque := braking.calculate_wheel_brake_torque(config, wheel, service_brake, handbrake)
        var tire_forces := tires.calculate_forces(config, wheel, handbrake)
        var longitudinal_force := float(tire_forces.get("longitudinal_n", 0.0))
        var lateral_force := float(tire_forces.get("lateral_n", 0.0))
        if bool(wheel.get("contact", false)):
            var wheel_forward: Vector3 = wheel.get("wheel_forward", forward)
            var wheel_right: Vector3 = wheel.get("wheel_right", right)
            var point: Vector3 = wheel.get("contact_point", state.transform.origin)
            var force := wheel_forward * longitudinal_force + wheel_right * lateral_force
            state.apply_force(force, point - state.transform.origin)
            total_longitudinal_force += longitudinal_force
            total_lateral_force += lateral_force
        var omega := float(wheel.get("omega", 0.0))
        var wheel_inertia := maxf(config.wheel_inertia_kg_m2, 0.05)
        var unbraked_torque := drive_torque - longitudinal_force * config.wheel_radius
        var omega_before_brake := omega + unbraked_torque / wheel_inertia * dt
        if brake_torque > 0.0:
            var brake_direction := signf(omega_before_brake)
            if absf(omega_before_brake) < 0.1:
                brake_direction = signf(float(wheel.get("longitudinal_speed", 0.0)))
            var brake_delta := brake_torque / wheel_inertia * dt
            if absf(omega_before_brake) <= brake_delta:
                omega = 0.0
            else:
                omega = omega_before_brake - brake_direction * brake_delta
        else:
            omega = omega_before_brake
        wheel["omega"] = clampf(omega, -500.0, 500.0)
        wheel["longitudinal_force"] = longitudinal_force
        wheel["lateral_force"] = lateral_force
        wheel["slip_angle"] = float(tire_forces.get("slip_angle_rad", 0.0))
        wheel["long_slip"] = float(tire_forces.get("slip_ratio", 0.0))
        wheel["grip_usage"] = float(tire_forces.get("grip_usage", 0.0))
        wheel_states[index] = wheel
        wheel_loads.append(float(wheel.get("normal_load", 0.0)))
        wheel_long_forces.append(longitudinal_force)
        wheel_lat_forces.append(lateral_force)
        wheel_slip_angles.append(rad_to_deg(float(tire_forces.get("slip_angle_rad", 0.0))))
        wheel_slip_ratios.append(float(tire_forces.get("slip_ratio", 0.0)))
        wheel_grip_usage.append(float(tire_forces.get("grip_usage", 0.0)))
        var collider := wheel.get("collider") as Node
        wheel_force_details.append({
            "name": String(wheel.get("name", "wheel_%d" % index)),
            "is_front": bool(wheel.get("is_front", false)),
            "contact": bool(wheel.get("contact", false)),
            "compression_m": float(wheel.get("compression", 0.0)),
            "suspension_compression_velocity_mps": float(wheel.get("suspension_compression_velocity", 0.0)),
            "road_height_m": float(wheel.get("road_height_m", 0.0)),
            "suspension_force_n": float(wheel.get("suspension_force", 0.0)),
            "normal_load_n": float(wheel.get("normal_load", 0.0)),
            "drive_torque_nm": drive_torque,
            "brake_torque_nm": brake_torque,
            "longitudinal_force_n": longitudinal_force,
            "lateral_force_n": lateral_force,
            "slip_angle_deg": rad_to_deg(float(tire_forces.get("slip_angle_rad", 0.0))),
            "long_slip_ratio": float(tire_forces.get("slip_ratio", 0.0)),
            "grip_usage": float(tire_forces.get("grip_usage", 0.0)),
            "grip_capacity_n": float(tire_forces.get("grip_capacity_n", 0.0)),
            "longitudinal_capacity_n": float(tire_forces.get("longitudinal_capacity_n", 0.0)),
            "lateral_capacity_n": float(tire_forces.get("lateral_capacity_n", 0.0)),
            "omega_rad_s": omega,
            "surface_friction": float(wheel.get("surface_friction", 1.0)),
            "contact_point": wheel.get("contact_point", Vector3.ZERO),
            "contact_normal": wheel.get("contact_normal", up),
            "collider_name": collider.name if collider != null else "",
        })
    var air_density := 1.225 * PhysicsRuntimeConfig.air_density_multiplier
    var speed := velocity.length()
    var aerodynamic_drag_n := 0.0
    if speed > 0.1:
        aerodynamic_drag_n = 0.5 * air_density * config.drag_coefficient * config.frontal_area_m2 * speed * speed
        state.apply_central_force(-velocity.normalized() * aerodynamic_drag_n)
    var downforce := 0.5 * air_density * config.downforce_coefficient * config.frontal_area_m2 * speed * speed
    if contacts > 0 and downforce > 0.0:
        state.apply_central_force(-up * downforce)
    var local_angular := basis.inverse() * state.angular_velocity
    var yaw_inertia := 1.0 / maxf(up.dot(state.inverse_inertia_tensor * up), 0.000001)
    var net_longitudinal_acceleration := total_longitudinal_force / maxf(config.mass_kg, 1.0)
    var brake_deceleration := maxf(-signf(forward_speed) * net_longitudinal_acceleration, 0.0) if service_brake > 0.0 or handbrake > 0.0 else 0.0
    return {
        "vehicle_id": String(config.vehicle_id),
        "speed_mps": forward_speed,
        "speed_kmh": absf(forward_speed) * 3.6,
        "linear_speed_mps": speed,
        "engine_rpm": drivetrain.engine_rpm,
        "gear": "R" if reverse else str(drivetrain.current_gear),
        "throttle": drive_input,
        "brake": service_brake,
        "handbrake": handbrake,
        "steering": float(controls.get("steering", 0.0)),
        "slip_angle_deg": rad_to_deg(slip_angle),
        "yaw_rate": state.angular_velocity.dot(up),
        "yaw_rate_rad_s": state.angular_velocity.dot(up),
        "roll_rate_rad_s": local_angular.x,
        "pitch_rate_rad_s": local_angular.z,
        "wheel_contacts": contacts,
        "wheel_contact_details": wheel_force_details,
        "is_reversing": reverse,
        "wheel_loads": wheel_loads,
        "wheel_slip_angles_deg": wheel_slip_angles,
        "wheel_long_slip_ratios": wheel_slip_ratios,
        "wheel_longitudinal_forces_n": wheel_long_forces,
        "wheel_lateral_forces_n": wheel_lat_forces,
        "wheel_grip_usages": wheel_grip_usage,
        "linear_velocity": state.linear_velocity,
        "angular_velocity": state.angular_velocity,
        "body_forward": forward,
        "forward_speed_mps": forward_speed,
        "drive_torque_nm": axle_torque,
        "drive_acceleration_mps2": net_longitudinal_acceleration,
        "longitudinal_acceleration_mps2": net_longitudinal_acceleration,
        "lateral_acceleration_mps2": total_lateral_force / maxf(config.mass_kg, 1.0),
        "brake_deceleration_mps2": brake_deceleration,
        "aerodynamic_drag_n": aerodynamic_drag_n,
        "downforce_n": downforce,
        "differential_left_torque_nm": float(torque_split.get("left_torque_nm", 0.0)),
        "differential_right_torque_nm": float(torque_split.get("right_torque_nm", 0.0)),
        "contact_factor": float(contacts) / maxf(float(wheel_states.size()), 1.0),
        "surface_grip_factor": total_surface_load / maxf(total_load, 0.001),
        "average_driven_wheel_omega": average_omega,
        "traction_control_scale": 1.0,
        "yaw_inertia_kg_m2": yaw_inertia,
    }
