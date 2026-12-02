extends SceneTree
## Isolate the four wiring steps, while using the real station, catalog scenes,
## procedure rules, perspective camera and PrecisionSession hand samples.

const Station := preload("res://workbench/manual/front_io_station.gd")
const Procedures := preload("res://workbench/manual/bench_procedures.gd")

class WiringSteps extends RefCounted:
	var active := false
	var procedures := Procedures.new()
	var calls := 0

	func current_step() -> int:
		for number in range(45, 49):
			if not procedures.complete(number):
				return number
		return 49

	func options(step: int) -> Dictionary:
		return procedures.options(step)

	func perform(step: int, source: StringName, target: StringName) -> String:
		calls += 1
		return procedures.perform(step, source, target)

var game: Node3D
var io := Station.new()
var training := WiringSteps.new()
var checks := 0
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)

func click(local_point: Vector3) -> bool:
	var screen: Vector2 = game.fixed_camera.unproject_position(io.to_global(local_point))
	check(root.get_visible_rect().has_point(screen), "Target projects inside the 720p viewport")
	return io.click_at(screen)

func check_wrong_power_pins(point: Vector3, pin_label: String) -> void:
	check(click(point), "Click reaches the %s pins" % pin_label)
	var message: String = io._message.text
	check(pin_label in message, "Station identifies the selected %s pins" % pin_label)
	check("JFP1" in message and "PWR SW" in message and "6、8" in message, "Station points to JFP1 PWR SW pins 6 and 8 after selecting %s" % pin_label)
	check(game.status.text == message, "Workbench shows the same correction for %s" % pin_label)
	check(training.current_step() == 45 and io._selected == &"power_sw", "Selecting %s keeps POWER SW in hand at step 45" % pin_label)

func touch(local_point: Vector3, pinch: bool, press: bool = false) -> void:
	var palm := Transform3D(Basis.IDENTITY, io.to_global(local_point))
	game.precision.set_hand(0, palm, pinch, false, press, true)
	io.tick_xr(game.precision)

func hit_center(id: StringName) -> Vector3:
	for hit in io._hits:
		if hit.id == id:
			return hit.box.get_center()
	return Vector3.INF

func run() -> void:
	root.size = Vector2i(1280, 720)
	game = load("res://workbench/main.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	game.set_precision_mode(true)
	game.add_child(io)
	io.setup(game, training)
	game.precision_desktop.orbit.set_preset(0, true)
	game.precision_desktop.orbit.focus_point(io.focus_point(), 0.45)
	game.precision_desktop.orbit.snap_to_goal()
	check(not io.is_active() and not click(Vector3(0, 0.023, 0.064)), "Free assembly does not intercept front-I/O clicks")
	game.installed[&"board"] = true
	training.active = true
	io.refresh()
	check(io.is_active() and io._step == 45, "First physical wiring step opens")
	var first_tray := io._tray
	io.refresh()
	check(first_tray == io._tray, "Idle refresh keeps the same meshes")
	check(not click(Vector3(0.206, 0.012, 0.042)), "A click outside the tray passes through")
	check(click(Vector3(0.09, 0.007, -0.010)) and training.calls == 0, "Socket alone gives guidance")
	check(click(Vector3(0, 0.023, 0.064)) and io._selected == &"power_sw", "Mouse click picks the switch connector")
	check_wrong_power_pins(Vector3(0.11, 0.007, -0.069), "复位开关")
	check_wrong_power_pins(Vector3(-0.108, 0.007, -0.010), "电源指示灯")
	check(click(Vector3(0.01016, 0.020, -0.03484)) and training.current_step() == 46, "Power button seats on JFP1 pins 6 and 8")
	check(io._installed.get(&"power_sw", {}).get("target") == &"jfp1_power", "Chassis shows the installed JFP1 cable")
	# A placement submitted in the handbook must render in the case as well.
	training.perform(46, &"hd_audio", &"jaud1")
	io.refresh()
	check(io._step == 47 and io._installed.has(&"hd_audio"), "Completing audio through the handbook refreshes the bench and chassis")
	check(click(hit_center(&"usb_c_lead")) and click(hit_center(&"front_usb_c_header")) and io._step == 47, "Type-E seats first and the USB-A lead remains")
	check(not click(Vector3(0.0765, 0.023, 0.064)), "Installed plug stops responding on the source side")
	check(click(hit_center(&"usb_a_lead")) and click(hit_center(&"front_usb_a_header")) and io._step == 48, "USB-A seats independently")
	var upper := hit_center(&"fan_front_top")
	touch(upper, true)
	check(io._selected == &"fan_front_top", "XR contact and trigger edge pick the upper intake wire")
	var old_calls := training.calls
	touch(hit_center(&"sys_fan3"), true, true)
	check(training.calls == old_calls, "Deepening a held trigger does not place the wire a second time")
	touch(upper, false)
	touch(hit_center(&"cpu_fan1"), false, true)
	check(training.calls == old_calls + 1 and io._selected == &"fan_front_top", "CPU_FAN1 receives a real rejected placement from XR")
	touch(upper, false)
	touch(hit_center(&"sys_fan3"), true)
	check(training.procedures.placed_target(48, &"fan_front_top") == &"sys_fan3", "Upper intake can take SYS_FAN3")
	var lower := hit_center(&"fan_front_bottom")
	touch(lower, false)
	touch(lower, true)
	touch(lower, false)
	touch(hit_center(&"sys_fan3"), true)
	check(training.current_step() == 48 and io._selected == &"fan_front_bottom", "Occupied SYS_FAN3 leaves the lower lead selected")
	touch(lower, false)
	touch(hit_center(&"sys_fan2"), true)
	check(training.current_step() == 49 and not io.is_active() and io._tray == null, "Last placement releases the bench for ordinary input")
	check(io._installed.size() == 6, "All six accepted harnesses remain on the installed board")
	training.procedures.reset()
	training.active = false
	io.refresh()
	check(io._installed.is_empty() and not io._case_wires.visible, "Reset removes every placed cable")
	print("Front-I/O station: %d checks, %d failures" % [checks, failures])
	quit(int(failures != 0))
