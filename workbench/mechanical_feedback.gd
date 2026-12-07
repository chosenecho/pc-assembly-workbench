extends Node3D

const SAMPLE_RATE := 24000
const SPIN_UP_RPM_PER_SECOND := 1550.0
const COAST_RPM_PER_SECOND := 900.0

class Fan:
	var rotor: Node3D
	var axis: Vector3
	var wind: AudioStreamPlayer3D
	var rpm := 0.0
	var rest: Basis
	var angle := 0.0

var fans: Dictionary[StringName, Fan] = {}
var _snap: AudioStreamWAV
var _switch: AudioStreamWAV
var _air: AudioStreamWAV
var _button_return: Tween
var _button_rest: float
var _button: Node3D


func _ready() -> void:
	_snap = _impact(false)
	_switch = _impact(true)
	_air = _wind_stream()


func _exit_tree() -> void:
	for child in get_children():
		if child is AudioStreamPlayer3D:
			child.stop()
			child.queue_free()


func _speaker(parent: Node3D, label: String, stream: AudioStreamWAV) -> AudioStreamPlayer3D:
	var speaker := AudioStreamPlayer3D.new()
	speaker.name = label
	speaker.stream = stream
	speaker.unit_size = 0.75
	speaker.max_distance = 4.0
	parent.add_child(speaker, true)
	return speaker


func click_clip(point: Vector3, opened: bool, pcie := false) -> void:
	var voice := _speaker(self, "LatchClick", _snap)
	voice.global_position = point
	voice.pitch_scale = (0.80 if pcie else 1.0) * (1.14 if opened else 0.94)
	voice.volume_db = -7.0 if opened else -4.5
	voice.finished.connect(voice.queue_free)
	voice.play()


## P4: Graded material-aware physical impact sound (pitch & volume modulated by material + speed + mass).
func play_impact(point: Vector3, material_kind: StringName, speed: float, mass_kg: float) -> void:
	if not is_inside_tree():
		return
	var base_pitch := 0.95
	match material_kind:
		&"esd_mat":
			base_pitch = 0.56
		&"painted_steel":
			base_pitch = 0.68
		&"pcb_fr4":
			base_pitch = 1.06
		&"tempered_glass":
			base_pitch = 1.48
		&"stainless_steel":
			base_pitch = 1.62
		&"aluminum_fin":
			base_pitch = 1.18
	var mass_mod := clampf(1.08 - log(maxf(mass_kg, 0.01) + 1.0) * 0.22, 0.52, 1.25)
	var intensity := clampf((speed - 0.15) / 2.2, 0.12, 1.0)
	var voice := _speaker(self, "ImpactAudio", _switch if material_kind in [&"tempered_glass", &"stainless_steel"] else _snap)
	voice.global_position = point
	voice.pitch_scale = clampf(base_pitch * mass_mod, 0.35, 2.2)
	voice.volume_db = lerpf(-18.0, -1.5, intensity)
	voice.finished.connect(voice.queue_free)
	voice.play()


func play_click(pitch := 1.0, strength := 0.4) -> void:
	if not is_inside_tree():
		return
	var voice := _speaker(self, "PropClick", _snap)
	voice.pitch_scale = clampf(pitch, 0.35, 2.2)
	voice.volume_db = lerpf(-16.0, -3.0, clampf(strength, 0.05, 1.0))
	voice.finished.connect(voice.queue_free)
	voice.play()


func press_power(button: Node3D) -> void:
	var click := _speaker(self, "SwitchClick", _switch)
	click.global_position = button.global_position
	click.volume_db = -6.0
	click.finished.connect(click.queue_free)
	click.play()
	if is_instance_valid(_button_return):
		_button_return.kill()
	if _button != button:
		_button = button
		_button_rest = button.position.x
	button.position.x = _button_rest - 0.0018
	_button_return = create_tween()
	_button_return.tween_interval(0.045)
	_button_return.tween_property(button, "position:x", _button_rest, 0.075).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func add_fan(id: StringName, rotor: Node3D, axis: Vector3, with_sound := true) -> void:
	var fan := Fan.new()
	fan.rotor = rotor
	fan.axis = axis
	fan.rest = rotor.basis
	if with_sound:
		fan.wind = _speaker(rotor, "FanWind", _air)
	fans[id] = fan


func spin(id: StringName, target_rpm: float, delta: float) -> void:
	var fan := fans[id]
	if target_rpm == 0.0 and fan.rpm == 0.0:
		return
	var previous := fan.rpm
	var acceleration := SPIN_UP_RPM_PER_SECOND if target_rpm > previous else COAST_RPM_PER_SECOND
	fan.rpm = move_toward(previous, target_rpm, acceleration * delta)
	var ramp_seconds := absf(fan.rpm - previous) / acceleration
	var turns := ((previous + fan.rpm) * 0.5 * ramp_seconds + fan.rpm * (delta - ramp_seconds)) / 60.0
	fan.angle = fposmod(fan.angle + TAU * turns, TAU)
	fan.rotor.basis = fan.rest * Basis(fan.axis, fan.angle)
	if fan.wind == null:
		return
	if fan.rpm == 0.0:
		fan.wind.stop()
		return
	var speed := clampf(fan.rpm / 1200.0, 0.0, 1.5)
	fan.wind.pitch_scale = 0.55 + 0.64 * speed
	fan.wind.volume_db = linear_to_db(maxf(0.0001, 0.36 * speed))
	if previous == 0.0:
		# Stagger equal-speed fans so their shared loop does not sum in phase.
		fan.wind.play(_air.get_length() * (float(id.hash() % 73) / 73.0))


func reset() -> void:
	for fan: Fan in fans.values():
		fan.rpm = 0.0
		fan.angle = 0.0
		fan.rotor.basis = fan.rest
		if fan.wind:
			fan.wind.stop()
	if is_instance_valid(_button_return):
		_button_return.kill()
	if is_instance_valid(_button):
		_button.position.x = _button_rest
	for voice: Node in get_children():
		if voice is AudioStreamPlayer3D:
			voice.stop()
			voice.queue_free()


func _impact(button: bool) -> AudioStreamWAV:
	var duration := 0.075 if button else 0.091
	var frames := roundi(duration * SAMPLE_RATE)
	var pcm := PackedByteArray()
	pcm.resize(frames * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 412 if button else 803
	var resonance := 1460.0 if button else 840.0
	for frame in frames:
		var t := float(frame) / SAMPLE_RATE
		var echo := maxf(0.0, t - (0.036 if button else 0.009))
		var body := sin(TAU * resonance * t) + 0.45 * sin(TAU * resonance * 2.37 * t)
		var sample := (0.34 * body + 0.29 * rng.randf_range(-1.0, 1.0)) * exp(-205.0 * t) * minf(t * 3500.0, 1.0)
		sample += 0.27 * sin(TAU * resonance * 0.72 * echo) * exp(-215.0 * echo)
		pcm.encode_s16(frame * 2, roundi(sample * 32767.0))
	return _pcm_stream(pcm)


func _wind_stream() -> AudioStreamWAV:
	var frames := SAMPLE_RATE
	var pcm := PackedByteArray()
	pcm.resize(frames * 2)
	var rng := RandomNumberGenerator.new()
	var low := 0.0
	var mid := 0.0
	# Warm the filters on the same deterministic noise period for a continuous loop seam.
	for cycle in 2:
		rng.seed = 72319
		for frame in frames:
			var noise := rng.randf_range(-1.0, 1.0)
			low = lerpf(low, noise, 0.075)
			mid = lerpf(mid, noise, 0.37)
			if cycle == 1:
				var t := float(frame) / SAMPLE_RATE
				var air := (0.81 * low + 0.32 * (mid - low)) * (0.91 + 0.09 * sin(TAU * 83.0 * t))
				var motor := 0.059 * sin(TAU * 83.0 * t) + 0.018 * sin(TAU * 166.0 * t)
				pcm.encode_s16(frame * 2, roundi((air + motor) * 32767.0))
	var stream := _pcm_stream(pcm)
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = frames
	return stream


func _pcm_stream(pcm: PackedByteArray) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.data = pcm
	return stream
