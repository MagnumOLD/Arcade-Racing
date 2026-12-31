class_name VehicleConfig
extends Resource

enum SuspensionMode { ARCADE_RIDE_HEIGHT, SPRING_DAMPER }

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

@export_group("Visual Assembly")
@export var wheel_rotating_part_names: Dictionary = {}
@export var brake_caliper_names: Dictionary = {}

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
@export var wheel_anchor_inset_m: float = 0.0

@export_group("Suspension")
@export var suspension_mode: SuspensionMode = SuspensionMode.ARCADE_RIDE_HEIGHT
@export var suspension_rest_length: float = 0.34
@export var suspension_compression_travel_m: float = 0.10
@export var suspension_rebound_travel_m: float = 0.06
@export var suspension_spring_stiffness_n_m: float = 42000.0
@export var suspension_damping_n_s_m: float = 4750.0

@export_group("Arcade Ride Height")
@export var ride_height_m: float = 0.60
@export_range(1.0, 30.0, 0.5) var ride_height_smoothing: float = 12.0

@export_group("Tyres")
@export var tire_static_friction: float = 1.25
@export var tire_sliding_friction: float = 0.92
@export_range(0.0, 1.0, 0.01) var tire_high_slip_lateral_grip_ratio: float = 0.90
@export var tire_peak_slip_angle_rad: float = 0.14
@export var tire_slide_angle_rad: float = 0.55
@export_range(0.01, 0.5, 0.01) var tire_peak_slip_ratio: float = 0.12
@export_range(0.1, 2.0, 0.01) var tire_slide_slip_ratio: float = 0.8
@export_range(0.0, 0.3, 0.005) var tire_load_sensitivity: float = 0.08
@export_range(0.5, 1.8, 0.01) var front_tire_grip_multiplier: float = 1.0
@export_range(0.5, 1.8, 0.01) var rear_tire_grip_multiplier: float = 1.0

@export_group("Wheel Dynamics")
@export var wheel_inertia_kg_m2: float = 1.25

@export_group("Steering and Brakes")
@export var max_steer_angle_rad: float = 0.55
@export var steering_rate_deg_s: float = 120.0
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
@export_range(0.5, 1.0, 0.01) var shift_torque_retention: float = 0.78
@export var final_drive_ratio: float = 3.90
@export var drivetrain_efficiency: float = 0.88
@export_range(0.5, 2.0, 0.01) var engine_torque_multiplier: float = 1.0
@export var reverse_gear_ratio: float = 3.10
@export var engine_braking_nm: float = 65.0
@export var engine_rpm_response: float = 7.0
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array([3.50, 2.20, 1.52, 1.18, 0.94, 0.78])
@export var torque_rpm_points: PackedFloat32Array = PackedFloat32Array([850.0, 1500.0, 2500.0, 3500.0, 4500.0, 5500.0, 6500.0, 7500.0, 9000.0])
@export var torque_nm_points: PackedFloat32Array = PackedFloat32Array([150.0, 190.0, 235.0, 275.0, 305.0, 314.0, 300.0, 270.0, 190.0])

@export_group("Differential")
@export_range(0.0, 1.0, 0.01) var front_differential_locking_strength: float = 0.0
@export_range(0.0, 1.0, 0.01) var rear_differential_locking_strength: float = 0.0
@export_range(0.0, 1.0, 0.01) var center_differential_locking_strength: float = 0.0

@export_group("Aerodynamics")
@export var drag_coefficient: float = 0.42
@export var frontal_area_m2: float = 2.0
@export var downforce_coefficient: float = 0.65

@export_group("Collision")
@export_flags_3d_physics var wheel_query_collision_mask: int = 1

@export_group("Arcade Drift Behaviour")
@export var wheel_spin_inertia_kg_m2: float = 1.2
@export var suspension_force_limit_multiplier: float = 2.2
@export var front_grip: float = 1.28
@export var rear_grip: float = 1.18
@export var front_drift_retention: float = 0.95
@export var rear_drift_retention: float = 0.72
@export var drift_start_angle_deg: float = 9.0
@export var drift_full_angle_deg: float = 34.0
@export var lateral_response: float = 4.8
@export var longitudinal_response: float = 0.9
@export var handbrake_grip_multiplier: float = 0.42
@export var max_steer_angle_deg: float = 33.0
@export var steering_speed_reference_mps: float = 75.0
@export var service_brake_force_n: float = 18000.0
@export var handbrake_force_n: float = 10500.0

@export_group("Arcade Motion")
@export_range(1.0, 14.0, 0.1) var arcade_yaw_response: float = 6.5
@export_range(0.5, 5.0, 0.1) var arcade_yaw_rate_limit: float = 2.8
@export_range(0.2, 8.0, 0.1) var arcade_lateral_resistance: float = 2.8
@export_range(0.05, 2.0, 0.05) var arcade_drift_resistance: float = 0.35
@export_range(2.0, 25.0, 0.5) var arcade_drift_onset_deg: float = 8.0
@export_range(10.0, 45.0, 0.5) var arcade_drift_full_angle_deg: float = 26.0
@export_range(0.0, 1.5, 0.05) var arcade_drift_throttle_bias: float = 1.1
@export_range(0.0, 3.0, 0.05) var arcade_handbrake_yaw_gain: float = 1.2
@export_range(0.5, 2.0, 0.05) var arcade_acceleration_scale: float = 1.0
@export_range(0.5, 2.0, 0.05) var arcade_braking_scale: float = 1.0
@export_range(2.0, 30.0, 0.5) var arcade_wheel_spin_response: float = 12.0

