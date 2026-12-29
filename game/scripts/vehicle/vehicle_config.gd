class_name VehicleConfig
extends Resource

@export_group("Identity")
@export var vehicle_id: StringName = &"vehicle"
@export var display_name: String = "Vehicle"

@export_group("Model")
@export var model_offset: Vector3 = Vector3.ZERO
@export var model_yaw_offset: float = PI
@export var wheel_names: PackedStringArray = PackedStringArray()
@export var front_wheel_names: PackedStringArray = PackedStringArray()
@export var driven_wheel_names: PackedStringArray = PackedStringArray()
@export var wheel_spin_axis: Vector3 = Vector3.RIGHT

@export_group("Chassis")
@export var mass_kg: float = 1400.0
@export var center_of_mass_offset: Vector3 = Vector3(0.0, -0.15, 0.0)
@export var collision_size: Vector3 = Vector3(1.8, 0.6, 4.2)
@export var collision_offset: Vector3 = Vector3(0.0, 0.0, 0.0)
@export var linear_damp: float = 0.02
@export var angular_damp: float = 0.35

@export_group("Wheel Geometry")
@export var wheel_radius: float = 0.32
@export var wheelbase_m: float = 2.5
@export var track_width_m: float = 1.55

@export_group("Suspension")
@export var suspension_rest_length: float = 0.34
@export var suspension_travel: float = 0.20 # Legacy travel retained for non-RX7 vehicles.
@export var suspension_compression_travel_m: float = 0.10
@export var suspension_rebound_travel_m: float = 0.06
@export var front_spring_stiffness_n_m: float = 24000.0
@export var rear_spring_stiffness_n_m: float = 24000.0
@export var front_damper_compression_n_s_m: float = 4200.0
@export var rear_damper_compression_n_s_m: float = 4200.0
@export var front_damper_rebound_n_s_m: float = 3600.0
@export var rear_damper_rebound_n_s_m: float = 3600.0
@export_range(0.3, 1.0, 0.01) var suspension_alignment_factor: float = 0.85
@export var front_anti_roll_stiffness_n_m: float = 4500.0
@export var rear_anti_roll_stiffness_n_m: float = 4500.0
@export_range(0.60, 0.95, 0.01) var bump_stop_start_ratio: float = 0.80
@export_range(0.5, 10.0, 0.1) var bump_stop_stiffness_multiplier: float = 2.5
@export_range(0.5, 10.0, 0.1) var rebound_stop_stiffness_multiplier: float = 5.0

@export_group("Tyres")
@export var tire_static_friction: float = 1.25
@export var tire_sliding_friction: float = 0.92
@export var lateral_stiffness: float = 8.5
@export var longitudinal_stiffness: float = 10.0
@export var tire_peak_slip_angle_rad: float = 0.14
@export var tire_slide_angle_rad: float = 0.55
@export var tire_peak_slip_ratio: float = 0.12
@export var tire_slide_slip_ratio: float = 0.65
@export_range(0.0, 1.0, 0.01) var traction_control_strength: float = 0.90
@export var wheel_inertia_kg_m2: float = 1.25

@export_group("Steering and Brakes")
@export var max_steer_angle_rad: float = 0.55
@export var high_speed_steer_factor: float = 0.38
@export_range(0.4, 0.8, 0.01) var front_brake_bias: float = 0.58
@export var max_brake_torque_nm: float = 4200.0
@export var handbrake_torque_nm: float = 6200.0

@export_group("Engine and Transmission")
@export var idle_rpm: float = 900.0
@export var redline_rpm: float = 9000.0
@export var shift_up_rpm: float = 8200.0
@export var shift_down_rpm: float = 3600.0
@export var shift_time_s: float = 0.28
@export var final_drive_ratio: float = 3.90
@export var drivetrain_efficiency: float = 0.88
@export_range(0.5, 2.0, 0.01) var engine_torque_multiplier: float = 1.0
@export var reverse_gear_ratio: float = 3.10
@export var engine_braking_nm: float = 65.0
@export var engine_rpm_response: float = 7.0
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array([3.50, 2.20, 1.52, 1.18, 0.94, 0.78])
@export var torque_rpm_points: PackedFloat32Array = PackedFloat32Array([850.0, 1500.0, 2500.0, 3500.0, 4500.0, 5500.0, 6500.0, 7500.0, 9000.0])
@export var torque_nm_points: PackedFloat32Array = PackedFloat32Array([150.0, 190.0, 235.0, 275.0, 305.0, 314.0, 300.0, 270.0, 190.0])

@export_group("Aerodynamics")
@export var drag_coefficient: float = 0.42
@export var frontal_area_m2: float = 2.0
@export var downforce_coefficient: float = 0.65

@export_group("Handling Assists")
@export var rear_assist_p280: float = 0.0
@export var rear_assist_p284: float = 2.5
@export var rear_assist_ramp_rate: float = 1.0
@export var yaw_assist_strength: float = 1.8
@export var yaw_assist_drift_threshold_rad: float = 0.18

@export_group("Collision")
@export_flags_3d_physics var wheel_query_collision_mask: int = 1


func torque_at_rpm(rpm: float) -> float:
    if torque_rpm_points.is_empty() or torque_nm_points.is_empty():
        return 0.0
    var count: int = mini(torque_rpm_points.size(), torque_nm_points.size())
    if count == 1:
        return torque_nm_points[0]
    var sample_rpm: float = clampf(rpm, torque_rpm_points[0], torque_rpm_points[count - 1])
    for index in range(count - 1):
        var low_rpm: float = torque_rpm_points[index]
        var high_rpm: float = torque_rpm_points[index + 1]
        if sample_rpm <= high_rpm:
            var blend: float = inverse_lerp(low_rpm, high_rpm, sample_rpm)
            return lerpf(torque_nm_points[index], torque_nm_points[index + 1], blend)
    return torque_nm_points[count - 1]
