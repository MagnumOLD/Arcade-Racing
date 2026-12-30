class_name ArcadeVehiclePhysics
extends RefCounted

const RoadContact = preload("res://game/scripts/vehicle/arcade_road_contact.gd")
const GripModel = preload("res://game/scripts/vehicle/arcade_grip_model.gd")
const PowerSystem = preload("res://game/scripts/vehicle/arcade_power_system.gd")
const BodyDynamics = preload("res://game/scripts/vehicle/arcade_body_dynamics.gd")
const Braking = preload("res://game/scripts/vehicle/arcade_braking.gd")
const SpeedEffects = preload("res://game/scripts/vehicle/arcade_speed_effects.gd")

var road_contact = RoadContact.new()
var power_system = PowerSystem.new()
var body_dynamics = BodyDynamics.new()

func initialize(config: VehicleConfig, body: RigidBody3D, wheel_states: Array[Dictionary]) -> void:
    road_contact.reset()
    for _wheel in wheel_states:
        road_contact.add_wheel_query(body, config)
    power_system.initialize(config)

func step(state: PhysicsDirectBodyState3D, body: RigidBody3D, config: VehicleConfig, controls: Dictionary, wheel_states: Array[Dictionary], steering_angle_rad: float) -> Dictionary:
    var dt := state.step
    var body_state := body_dynamics.read_state(state)
    var speed_mps := float(body_state["speed_mps"])
    var throttle_command := float(controls.get("throttle", 0.0))
    var brake_command := float(controls.get("brake", 0.0))
    var handbrake_input := float(controls.get("handbrake", 0.0))
    var steering_input := float(controls.get("steering", 0.0))

    road_contact.update(state, body, config, wheel_states, steering_angle_rad)

    var driven_omega_sum := 0.0
    var driven_count := 0
    for wheel in wheel_states:
        if bool(wheel.get("is_driven", false)):
            var wheel_speed := float(wheel.get("longitudinal_speed", 0.0))
            var omega := float(wheel.get("omega", 0.0))
            if absf(omega) < 0.5 and absf(wheel_speed) > 1.0:
                wheel["omega"] = wheel_speed / maxf(config.wheel_radius, 0.05)
            driven_omega_sum += float(wheel["omega"])
            driven_count += 1
    var average_driven_omega := driven_omega_sum / maxf(float(driven_count), 1.0)

    var reversing := power_system.update_reverse_state(throttle_command, brake_command, speed_mps)
    var throttle_input := brake_command if reversing else throttle_command
    var service_brake_input := 0.0 if reversing else brake_command
    var total_drive_torque := power_system.update(config, dt, average_driven_omega, speed_mps, throttle_input, reversing)
    var drive_wheel_count := maxi(driven_count, 1)

    var contact_count := 0
    var wheel_loads: Array[float] = []
    var wheel_slip_angles: Array[float] = []
    var wheel_long_slips: Array[float] = []
    var wheel_long_forces: Array[float] = []
    var wheel_lateral_forces: Array[float] = []
    var wheel_grip_usages: Array[float] = []
    var wheel_contact_details: Array[Dictionary] = []
    var driven_slip_sum := 0.0
    var driven_slip_count := 0

    for index in range(wheel_states.size()):
        var wheel: Dictionary = wheel_states[index]
        var omega := float(wheel.get("omega", 0.0))
        var is_driven := bool(wheel.get("is_driven", false))
        var longitudinal_force := 0.0
        var lateral_force := 0.0
        var slip_angle := 0.0
        var long_slip := 0.0
        var grip_usage := 0.0
        var surface_friction := float(wheel.get("surface_friction", 1.0))

        if bool(wheel.get("contact", false)) and float(wheel.get("normal_load", 0.0)) > 1.0:
            contact_count += 1
            var grip: Dictionary = GripModel.evaluate(wheel, config, handbrake_input)
            longitudinal_force = float(grip["longitudinal_force"])
            lateral_force = float(grip["lateral_force"])
            slip_angle = float(grip["slip_angle"])
            long_slip = float(grip["long_slip_ratio"])
            grip_usage = float(grip["grip_usage"])
            surface_friction = float(grip["surface_friction"])
            var wheel_forward: Vector3 = wheel["wheel_forward"]
            var wheel_right: Vector3 = wheel["wheel_right"]
            var contact_offset: Vector3 = wheel["contact_offset"]
            state.apply_force(wheel_forward * longitudinal_force + wheel_right * lateral_force, contact_offset)

        var drive_torque := total_drive_torque / float(drive_wheel_count) if is_driven else 0.0
        var brake_torque := Braking.wheel_brake_torque(config, wheel, service_brake_input, handbrake_input)
        var tyre_reaction := longitudinal_force * config.wheel_radius
        var net_torque := drive_torque - brake_torque - tyre_reaction
        var next_omega := clampf(omega + net_torque / maxf(config.wheel_spin_inertia_kg_m2, 0.1) * dt, -260.0, 260.0)
        var brake_reference := omega if absf(omega) > 0.2 else float(wheel.get("longitudinal_speed", 0.0))
        if brake_torque * brake_reference > 0.0 and next_omega * brake_reference < 0.0:
            next_omega = 0.0
        if absf(omega) < 0.2 and absf(float(wheel.get("longitudinal_speed", 0.0))) < 0.5 and absf(drive_torque) < 0.1 and maxf(service_brake_input, handbrake_input) > 0.1:
            next_omega = 0.0
        elif absf(next_omega) < 0.15 and absf(float(wheel.get("longitudinal_speed", 0.0))) < 0.5 and maxf(service_brake_input, handbrake_input) > 0.1:
            next_omega = 0.0

        wheel["omega"] = next_omega
        wheel["slip_angle"] = slip_angle
        wheel["long_slip"] = long_slip
        wheel["surface_friction"] = surface_friction
        wheel_states[index] = wheel

        var normal_load := float(wheel.get("normal_load", 0.0))
        wheel_loads.append(normal_load)
        wheel_slip_angles.append(absf(slip_angle))
        wheel_long_slips.append(absf(long_slip))
        wheel_long_forces.append(longitudinal_force)
        wheel_lateral_forces.append(lateral_force)
        wheel_grip_usages.append(grip_usage)
        if is_driven and bool(wheel.get("contact", false)):
            driven_slip_sum += absf(long_slip)
            driven_slip_count += 1

        var collider := wheel.get("collider") as Node
        wheel_contact_details.append({
            "name": String(wheel.get("name", "wheel_%d" % index)),
            "is_front": bool(wheel.get("is_front", false)),
            "contact": bool(wheel.get("contact", false)),
            "road_height_m": float(wheel.get("road_height_m", 0.0)),
            "compression_m": float(wheel.get("compression", 0.0)),
            "raw_compression_m": float(wheel.get("raw_compression", 0.0)),
            "suspension_compression_velocity_mps": float(wheel.get("suspension_compression_velocity", 0.0)),
            "suspension_force_n": float(wheel.get("suspension_force", 0.0)),
            "normal_load_n": normal_load,
            "longitudinal_force_n": longitudinal_force,
            "lateral_force_n": lateral_force,
            "grip_usage": grip_usage,
            "slip_angle_deg": rad_to_deg(slip_angle),
            "long_slip_ratio": long_slip,
            "omega_rad_s": next_omega,
            "contact_point": wheel.get("contact_point", Vector3.ZERO),
            "contact_normal": wheel.get("contact_normal", Vector3.UP),
            "surface_friction": surface_friction,
            "collider_name": collider.name if collider != null else "",
        })

    var up: Vector3 = body_state["up"]
    var right: Vector3 = body_state["right"]
    var basis: Basis = body_state["basis"]
    SpeedEffects.apply(state, config, up)
    var local_angular_velocity := basis.inverse() * state.angular_velocity
    var roll_angle := atan2(right.dot(Vector3.UP), up.dot(Vector3.UP))
    var average_driven_slip := driven_slip_sum / maxf(float(driven_slip_count), 1.0)
    return {
        "vehicle_id": String(config.vehicle_id),
        "speed_mps": speed_mps,
        "speed_kmh": absf(speed_mps) * 3.6,
        "engine_rpm": power_system.engine_rpm,
        "gear": "R" if reversing else str(power_system.current_gear),
        "throttle": throttle_input,
        "brake": service_brake_input,
        "handbrake": handbrake_input,
        "steering": steering_input,
        "slip_angle_deg": rad_to_deg(float(body_state["slip_angle_rad"])),
        "yaw_rate": float(body_state["yaw_rate_rad_s"]),
        "yaw_rate_rad_s": state.angular_velocity.dot(up),
        "roll_rate_rad_s": local_angular_velocity.x,
        "pitch_rate_rad_s": local_angular_velocity.z,
        "roll_angle_deg": rad_to_deg(roll_angle),
        "wheel_contacts": contact_count,
        "wheel_contact_details": wheel_contact_details,
        "is_reversing": reversing,
        "reverse_latched": reversing,
        "wheel_loads": wheel_loads,
        "wheel_slip_angles_deg": wheel_slip_angles.map(func(value): return rad_to_deg(value)),
        "wheel_long_slip_ratios": wheel_long_slips,
        "wheel_longitudinal_forces_n": wheel_long_forces,
        "wheel_lateral_forces_n": wheel_lateral_forces,
        "wheel_grip_usages": wheel_grip_usages,
        "linear_velocity": state.linear_velocity,
        "angular_velocity": state.angular_velocity,
        "body_forward": body_state["forward"],
        "forward_speed_mps": speed_mps,
        "linear_speed_mps": float(body_state["linear_speed_mps"]),
        "drive_torque_nm": total_drive_torque,
        "average_driven_wheel_omega": average_driven_omega,
        "average_driven_slip_ratio": average_driven_slip,
        "traction_control_scale": 1.0,
    }
