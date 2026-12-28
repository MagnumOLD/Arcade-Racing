extends Node3D

@export var vehicle: VehicleController
@export var output_sample_rate: int = 22050
@export var generator_buffer_seconds: float = 0.18

var _engine_player: AudioStreamPlayer3D
var _engine_playback: AudioStreamGeneratorPlayback
var _engine_phase: float = 0.0
var _tire_phase: float = 0.0
var _wind_phase: float = 0.0
var _smoothed_engine_gain: float = 0.0
var _smoothed_tire_gain: float = 0.0
var _smoothed_wind_gain: float = 0.0


func _ready() -> void:
    var generator := AudioStreamGenerator.new()
    generator.mix_rate = output_sample_rate
    generator.buffer_length = generator_buffer_seconds

    _engine_player = AudioStreamPlayer3D.new()
    _engine_player.name = "ProceduralVehicleAudio"
    _engine_player.stream = generator
    _engine_player.volume_db = -2.0
    _engine_player.unit_size = 8.0
    _engine_player.max_distance = 120.0
    _engine_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
    add_child(_engine_player)
    _engine_player.play()
    _engine_playback = _engine_player.get_stream_playback() as AudioStreamGeneratorPlayback


func _process(delta: float) -> void:
    if vehicle == null or _engine_playback == null or vehicle.config == null:
        return

    var rpm: float = maxf(vehicle.engine_rpm, vehicle.config.idle_rpm)
    var speed: float = absf(vehicle.speed_mps)
    var telemetry_data := vehicle.get_telemetry()
    var throttle: float = float(telemetry_data.get("throttle", 0.0))
    var slip_values: Array = telemetry_data.get("wheel_slip_angles_deg", [])
    var maximum_wheel_slip: float = 0.0
    for value in slip_values:
        maximum_wheel_slip = maxf(maximum_wheel_slip, float(value))

    var engine_target_gain: float = 0.075 + throttle * 0.105 + clampf(rpm / vehicle.config.redline_rpm, 0.0, 1.0) * 0.045
    var tire_target_gain: float = clampf((maximum_wheel_slip - 7.0) / 28.0, 0.0, 1.0) * 0.10
    var wind_target_gain: float = clampf(speed / 55.0, 0.0, 1.0) * 0.045
    _smoothed_engine_gain = lerpf(_smoothed_engine_gain, engine_target_gain, 1.0 - exp(-5.0 * delta))
    _smoothed_tire_gain = lerpf(_smoothed_tire_gain, tire_target_gain, 1.0 - exp(-8.0 * delta))
    _smoothed_wind_gain = lerpf(_smoothed_wind_gain, wind_target_gain, 1.0 - exp(-3.0 * delta))

    var firing_events_per_revolution: float = 2.0
    if vehicle.config.vehicle_id == &"challenger_concept":
        firing_events_per_revolution = 4.0
    var engine_frequency: float = maxf(24.0, rpm / 60.0 * firing_events_per_revolution)
    var tire_frequency: float = 1250.0 + maximum_wheel_slip * 16.0
    var wind_frequency: float = 65.0 + speed * 7.5

    var frames_available: int = _engine_playback.get_frames_available()
    if frames_available <= 0:
        return
    var buffer := PackedVector2Array()
    buffer.resize(frames_available)

    var engine_step: float = TAU * engine_frequency / float(output_sample_rate)
    var tire_step: float = TAU * tire_frequency / float(output_sample_rate)
    var wind_step: float = TAU * wind_frequency / float(output_sample_rate)

    for index in range(frames_available):
        var engine_wave: float = (
            sin(_engine_phase)
            + 0.38 * sin(_engine_phase * 2.0)
            + 0.18 * sin(_engine_phase * 3.0)
            + 0.08 * sin(_engine_phase * 4.0)
        ) * 0.52
        var rotary_whine: float = 0.0
        if vehicle.config.vehicle_id == &"rx7_fd3s":
            rotary_whine = sin(_engine_phase * 5.0) * 0.06
        var tire_wave: float = (
            sin(_tire_phase)
            + 0.24 * sin(_tire_phase * 1.73)
        ) * _smoothed_tire_gain
        var wind_wave: float = (
            sin(_wind_phase)
            + 0.35 * sin(_wind_phase * 0.47)
        ) * _smoothed_wind_gain
        var sample: float = engine_wave * _smoothed_engine_gain + rotary_whine * _smoothed_engine_gain + tire_wave + wind_wave
        sample = clampf(sample, -0.85, 0.85)
        buffer[index] = Vector2(sample, sample)

        _engine_phase = fmod(_engine_phase + engine_step, TAU)
        _tire_phase = fmod(_tire_phase + tire_step, TAU)
        _wind_phase = fmod(_wind_phase + wind_step, TAU)

    _engine_playback.push_buffer(buffer)
