extends SceneTree

const Visuals := preload("res://workbench/manual/procedure_visuals.gd")
const HardwareRules := preload("res://catalog/hardware_rules.gd")

# Exercise the visual layer independently of player input, precision, and POST.
class Bench extends Node3D:
	var catalog := HardwareRules.new()

	func add_box(parent: Node3D, at: Vector3, size: Vector3, _color: Color) -> void:
		var box := BoxMesh.new()
		box.size = size
		var model := MeshInstance3D.new()
		model.mesh = box
		model.position = at
		parent.add_child(model)

class Training extends RefCounted:
	var active := false
	var procedures := preload("res://workbench/manual/bench_procedures.gd").new()

var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var game := Bench.new()
	root.add_child(game)
	check(game.catalog.load_catalog(), "North chassis definition loads")
	var training := Training.new()
	var visuals := Visuals.new()
	visuals.setup(game, training)
	check(not visuals.is_visible_in_tree() and visuals.get_child_count() == 0, "Inactive handbook leaves the workbench clear")
	training.active = true
	visuals.refresh()
	var glass := visuals.get_node("GlassSidePanel") as Node3D
	var steel := visuals.get_node("PaddedPanelRack/CableSidePanel") as Node3D
	var closed := mesh_bounds(glass)
	check(glass.is_visible_in_tree() and not steel.is_visible_in_tree(), "Glass installed and steel backing already on the chassis")
	check(closed.size.is_equal_approx(Vector3(0.4225, 0.0103, 0.432)), "Native panel dimensions align with the horizontal case opening")
	check(absf(closed.end.y - 1.095) < 0.001 and absf(closed.get_center().x - 0.34675) < 0.001, "The glass face meets the North rim")
	var steel_nose := glass.find_child("*Narrow*steel*forward*", true, false) as MeshInstance3D
	check(steel_nose != null and (steel_nose.global_transform * steel_nose.get_aabb()).get_center().x > 0.48, "Steel front section faces the walnut intake")
	check(visuals.find_children("*", "CollisionObject3D", true, false).is_empty(), "Accessories add no collision or interaction targets")

	training.procedures.perform(5, &"glass_panel", &"padded_rack")
	visuals.refresh()
	var parked := mesh_bounds(glass)
	check(parked.end.z < -0.24 and parked.position.y >= 0.88, "Glass rests behind the chassis, clear of the assembly surface")
	check(not steel.is_visible_in_tree(), "Parking glass alone leaves the steel side installed")
	training.procedures.perform(5, &"cable_panel", &"panel_rack")
	visuals.refresh()
	check(steel.is_visible_in_tree(), "The second removal independently fills the rear slot")
	var axis := glass.global_basis.x
	var clearance := (steel.global_position - glass.global_position).dot(axis) - (0.0103 + 0.01145) * 0.5
	check(clearance > 0.02, "Separated padded channels keep both parked panels clear")
	training.procedures.perform(49, &"glass_panel", &"glass_track")
	visuals.refresh()
	check(mesh_bounds(glass).is_equal_approx(parked), "Premature trial fit leaves glass safely parked")
	training.procedures.perform(49, &"ties", &"back_channel")
	training.procedures.perform(49, &"cable_gpu", &"gpu_relief")
	training.procedures.perform(49, &"glass_panel", &"glass_track")
	visuals.refresh()
	check(mesh_bounds(glass).is_equal_approx(closed) and steel.is_visible_in_tree(), "Trial fitting glass leaves the steel panel on the rack")
	training.procedures.perform(49, &"cable_panel", &"back_track")
	visuals.refresh()
	check(not steel.is_visible_in_tree(), "Refitting the steel side clears the rear slot")
	training.procedures.reset()
	training.active = false
	visuals.refresh()
	check(not glass.is_visible_in_tree(), "Leaving training hides its hardware")
	training.active = true
	visuals.refresh()
	check(mesh_bounds(glass).is_equal_approx(closed) and not steel.is_visible_in_tree(), "Reset restores the initial panel positions")
	print("Panel bounds / closed ", closed, " / parked ", parked, " / slot clearance ", clearance)
	print("Procedure visuals: %d checks, %d failures" % [checks, failures])
	game.free()
	quit(int(failures != 0))

func mesh_bounds(parent: Node3D) -> AABB:
	var combined := AABB()
	for model: MeshInstance3D in parent.find_children("*", "MeshInstance3D", true, false):
		var bounds: AABB = model.global_transform * model.get_aabb()
		combined = bounds if combined.size == Vector3.ZERO else combined.merge(bounds)
	return combined

func check(passed: bool, message: String) -> void:
	checks += 1
	if not passed:
		failures += 1
		push_error(message)
