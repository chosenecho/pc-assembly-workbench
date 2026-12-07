extends Node3D

const MODEL := preload("res://assets/precision/electric_ph2_driver.scn")
const ContactPoses := preload("res://assembly/hands/glove_contact_poses.gd")
const PADDLE_TRAVEL := 0.0012
const ROCKER_ANGLE := deg_to_rad(8.0)
const ROCKER_TIME := 0.12
const RECOIL_TIME := 0.14
const SAMPLE_RATE := 24000
const LAMP_COLOR := Color(0.76, 0.89, 1.0)
const FORWARD_COLOR := Color(0.25, 0.95, 0.65)
const REVERSE_COLOR := Color(1.0, 0.56, 0.25)

enum Sound { MOTOR, START, TIGHT_STOP, LOOSE_STOP, SELECTOR }

var _model: Node3D
var _paddle: Node3D
var _paddle_rest: Vector3
var _rocker: Node3D
var _rocker_contact: Node3D
var _spindle: Node3D
var _model_rest: Basis
var _spindle_rest: Basis
var _worklight: SpotLight3D
var _emitter_materials: Array[StandardMaterial3D] = []
var _indicator: StandardMaterial3D
var _motor: AudioStreamPlayer3D
var _accent: AudioStreamPlayer3D
var _sounds: Array[AudioStreamWAV] = []
var _running := false
var _reverse := false
var _speed := 0.0
var _roll := 0.0
var _recoil_time := RECOIL_TIME
var _rocker_time := ROCKER_TIME
var _rocker_from := ROCKER_ANGLE
var _motor_gain := 0.0


func setup() -> void:
	if is_instance_valid(_model):
		return
	_model = MODEL.instantiate() as Node3D
	add_child(_model)
	_paddle = _model.find_child("Power_Paddle", true, false) as Node3D
	_rocker = _model.find_child("Direction_Rocker", true, false) as Node3D
	_rocker_contact = _model.find_child("Thumb_Rocker", true, false) as Node3D
	_spindle = _model.find_child("Spindle", true, false) as Node3D
	_model_rest = _model.basis
	_paddle_rest = _paddle.position
	_spindle_rest = _spindle.basis
	for i in range(1, 4):
		_emitter_materials.append(_emitter("Worklight_Lens_%d" % i))
	_indicator = _emitter("Directional_Lightpipe")
	_worklight = SpotLight3D.new()
	_worklight.name = "Worklight"
	_worklight.light_color = LAMP_COLOR
	_worklight.spot_angle = 14.0
	_worklight.spot_range = 0.145
	_worklight.spot_attenuation = 1.3
	_worklight.transform = Transform3D(Basis.looking_at(Vector3(0, -0.0095, -0.076)), Vector3(0, 0.007, -0.030))
	_model.add_child(_worklight)

	_sounds = [
		_make_sound(Sound.MOTOR, 0.10), _make_sound(Sound.START, 0.095),
		_make_sound(Sound.TIGHT_STOP, 0.055), _make_sound(Sound.LOOSE_STOP, 0.045),
		_make_sound(Sound.SELECTOR, 0.032),
	]
	_motor = _new_audio("Motor")
	_motor.stream = _sounds[Sound.MOTOR]
	_accent = _new_audio("ToolClick")
	update_visual(0.0, 0.0, 0.0, false, false, 0.0)


## Roll is the accepted, signed rotation in radians about Godot's local +Z.
func update_visual(press: float, lamp: float, roll: float, reverse: bool, running: bool, speed: float) -> void:
	_paddle.position = _paddle_rest - Vector3.UP * PADDLE_TRAVEL * clampf(press, 0.0, 1.0)
	if _rocker_time >= ROCKER_TIME:
		_rocker.rotation.z = -ROCKER_ANGLE if reverse else ROCKER_ANGLE
	var light_amount := clampf(lamp, 0.0, 1.0)
	for material in _emitter_materials:
		material.emission_energy_multiplier = light_amount * 3.1
	_worklight.visible = light_amount > 0.001
	_worklight.light_energy = light_amount * 0.42
	_indicator.emission = REVERSE_COLOR if reverse else FORWARD_COLOR
	_indicator.emission_energy_multiplier = 0.32 + light_amount * 0.8
	_reverse = reverse
	_roll = roll
	_speed = clampf(speed, 0.0, 1.0)
	if running and not _running:
		_recoil_time = 0.0
		_play_accent(Sound.START, -12.0)
		if not _motor.playing:
			_motor.volume_db = -60.0
			_motor.play()
	_running = running
	_apply_roll()


func rocker_position() -> Vector3:
	return _rocker_contact.global_position


func direction_changed() -> void:
	_rocker_from = _rocker.rotation.z
	_rocker_time = 0.0
	_play_accent(Sound.SELECTOR, -15.0)


func stop_feedback(tightening: bool) -> void:
	_play_accent(Sound.TIGHT_STOP if tightening else Sound.LOOSE_STOP, -8.0 if tightening else -14.0)


func fit_hand(shown: Dictionary, index: int, wrap: float, press: float) -> Dictionary:
	# Keep the existing desktop reach and its outgoing contact frame at the beginning.
	var weight := smoothstep(0.56, 1.0, wrap)
	if weight > 0.0:
		var contact: Transform3D = shown.pose
		var wrist := _model.global_transform * ContactPoses.electric_driver_wrist(index == 0)
		var phase := _rocker_time / ROCKER_TIME
		var thumb_reach := smoothstep(0.0, 0.50, phase) * (1.0 - smoothstep(0.52, 1.0, phase))
		shown.electric_driver_fit = {
			"wrist": contact.affine_inverse() * wrist,
			"weight": weight,
			"press": clampf(press, 0.0, 1.0),
			"thumb_reach": thumb_reach,
		}
	else:
		shown.erase("electric_driver_fit")
	return shown


func _process(delta: float) -> void:
	if not is_instance_valid(_model):
		return
	if _recoil_time < RECOIL_TIME:
		_recoil_time = minf(_recoil_time + delta, RECOIL_TIME)
		_apply_roll()
	if _rocker_time < ROCKER_TIME:
		_rocker_time = minf(_rocker_time + delta, ROCKER_TIME)
		var travel := smoothstep(0.30, 0.68, _rocker_time / ROCKER_TIME)
		_rocker.rotation.z = lerpf(_rocker_from, -ROCKER_ANGLE if _reverse else ROCKER_ANGLE, travel)
	if _motor.playing:
		var goal := lerpf(0.23, 0.44, _speed) if _running else 0.0
		_motor_gain = move_toward(_motor_gain, goal, delta * (6.0 if _running else 3.2))
		_motor.volume_db = linear_to_db(maxf(_motor_gain, 0.001))
		if _running:
			_motor.pitch_scale = lerpf(0.58, 1.19, _speed)
		else:
			_motor.pitch_scale = move_toward(_motor.pitch_scale, 0.36, delta * 6.0)
		if not _running and _motor_gain <= 0.001:
			_motor.stop()


func _apply_roll() -> void:
	var recoil_phase := _recoil_time / RECOIL_TIME
	var recoil := sin(PI * recoil_phase) * (1.0 - recoil_phase) * deg_to_rad(1.9)
	if _reverse:
		recoil = -recoil
	_model.basis = Basis(Vector3.BACK, recoil) * _model_rest
	# Cancel the shell's recoil at the spindle so the screw only sees the accepted roll.
	_spindle.basis = Basis(Vector3.BACK, _roll - recoil) * _spindle_rest


func _emitter(node_name: String) -> StandardMaterial3D:
	var lens := _model.find_child(node_name, true, false) as MeshInstance3D
	var material := (lens.mesh.surface_get_material(0) as StandardMaterial3D).duplicate() as StandardMaterial3D
	material.emission_enabled = true
	material.emission = LAMP_COLOR
	lens.set_surface_override_material(0, material)
	return material


func _new_audio(node_name: String) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.name = node_name
	player.unit_size = 0.7
	player.max_distance = 4.0
	add_child(player)
	return player


func _play_accent(sound: Sound, level_db: float) -> void:
	_accent.stream = _sounds[sound]
	_accent.volume_db = level_db
	_accent.play()


func _make_sound(kind: Sound, duration: float) -> AudioStreamWAV:
	var frame_count := roundi(duration * SAMPLE_RATE)
	var pcm := PackedByteArray()
	pcm.resize(frame_count * 2)
	for frame in frame_count:
		var time := float(frame) / SAMPLE_RATE
		var phase := time / duration
		var sample := 0.0
		match kind:
			Sound.MOTOR:
				var gear := sin(TAU * 340.0 * time) + 0.37 * sin(TAU * 760.0 * time) + 0.23 * sin(TAU * 1280.0 * time)
				sample = 0.21 * gear * (0.84 + 0.16 * cos(TAU * 60.0 * time))
			Sound.START:
				var sweep := TAU * time * lerpf(110.0, 240.0, phase)
				sample = 0.48 * sin(PI * phase) * (sin(sweep) + 0.29 * sin(sweep * 2.42))
			_:
				var frequency := 280.0 if kind == Sound.TIGHT_STOP else (430.0 if kind == Sound.LOOSE_STOP else 1250.0)
				var decay := (1.0 - phase) * exp(-7.0 * phase) * minf(time * 1700.0, 1.0)
				sample = 0.69 * decay * (sin(TAU * frequency * time) + 0.31 * sin(TAU * 1930.0 * time))
		pcm.encode_s16(frame * 2, roundi(sample * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.data = pcm
	if kind == Sound.MOTOR:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = frame_count
	return stream
