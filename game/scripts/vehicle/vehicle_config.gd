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
@export var wheel_spin_axis: Vector3 = Vector3.RIGHT
@export var wheel_radius: float = 0.32

@export_group("Chassis")
@export var mass_kg: float = 1400.0
@export var center_of_mass_offset: Vector3 = Vector3(0.0, -0.15, 0.0)
@export var collision_size: Vector3 = Vector3(1.8, 0.6, 4.2)
@export var collision_offset: Vector3 = Vector3.ZERO
@export var linear_damp: float = 0.05
@export var angular_damp: float = 0.8

@export_group("Engine and Transmission")
@export var acceleration_mps2: float = 9.5
@export var max_speed_kmh: float = 280.0
@export var reverse_acceleration_mps2: float = 5.0
@export var reverse_speed_kmh: float = 40.0
@export var brake_deceleration_mps2: float = 20.0
@export var handbrake_deceleration_mps2: float = 7.0
@export var coast_deceleration_mps2: float = 0.35
@export_range(0.5, 2.0, 0.01) var engine_torque_multiplier: float = 1.0
@export var engine_rpm_response: float = 5.0
@export var idle_rpm: float = 900.0
@export var redline_rpm: float = 9000.0
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array([3.5, 2.2, 1.52, 1.18, 0.94, 0.78])

@export_group("Tyres and Grip")
@export var grip_strength: float = 13.0
@export var drift_grip_strength: float = 3.5

@export_group("Steering")
@export var max_yaw_rate_degrees: float = 105.0
@export var max_wheel_steer_degrees: float = 34.0
@export var steering_low_speed_factor: float = 0.65
@export var steering_high_speed_factor: float = 0.85
@export var steering_high_speed_factor_visual: float = 0.42

@export_group("Turning and Drift")
@export var drift_angle_degrees: float = 24.0
@export var drift_initiation_speed_kmh: float = 30.0
@export var drift_build_rate: float = 5.5
@export var drift_recovery_rate: float = 2.5
@export var drift_turn_multiplier: float = 1.15
@export var handbrake_turn_multiplier: float = 0.18
@export var air_steering_factor: float = 0.25

@export_group("Vehicle Stability")
@export var stability_strength: float = 14.0
@export var drift_stability_strength: float = 3.5

@export_group("Suspension")
@export var ride_height_m: float = 0.60
@export var ground_probe_distance_m: float = 3.0
@export var ground_collision_mask: int = 1
@export var suspension_height_follow_speed_mps: float = 15.0
@export var airborne_follow_limit_mps: float = 1.5
@export var visual_roll_degrees: float = 5.0
@export var visual_pitch_degrees: float = 3.0
@export var visual_suspension_response: float = 8.0
