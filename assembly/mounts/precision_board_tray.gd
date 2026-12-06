extends Node3D

## Use the same board and slot nodes for bench assembly, carrying and case assembly.
const BENCH_PARTS: Array[StringName] = [&"cpu", &"ram_a", &"ram_b", &"ssd"]
const Collision := preload("res://assembly/precision_collision.gd")
# Separate hulls preserve the open corner between the two VRM heat sinks.
const CARRY_HULLS := [&"VRMSide", &"VRMTop"]
const CARRY_BOXES := [
	&"PCB", &"AM5Backplate", &"AM5Socket", &"AM5BracketNorth", &"AM5BracketSouth",
	&"RearIOHousing", &"ChipsetHeatsink", &"SecondaryM2Shield", &"M2Socket",
	&"DIMMA1", &"DIMMA2", &"DIMMB1", &"DIMMB2", &"PCIe1Slot", &"PCIe2Slot", &"PCIe3Slot",
	&"ATX24Socket", &"EPS1Socket", &"EPS2Socket", &"SATAStack",
]
var _heat_sink_hulls: Dictionary[Mesh, ConvexPolygonShape3D] = {}

var _game: Node3D
var _source_board: Node3D
var _source_parent: Node3D
var _source_pose: Transform3D
var _targets: Array[Node3D] = []
var _case_parents: Array[Node3D] = []
var _case_poses: Array[Transform3D] = []
var _board_poses: Array[Transform3D] = []
var _attached := false
var _carrier: Node3D


func setup(game: Node3D) -> void:
	_game = game
	_source_board = game.source_nodes[&"board"].model
	var case_board: Node3D = game.slot_nodes[&"board"].model
	for id: StringName in BENCH_PARTS:
		# Moving the slot preserves its outline and the model seating offset.
		_targets.append(game.slot_nodes[id].target)
	_targets.append(game.latch_target)
	_targets.append(game.ssd_lock)
	var world_to_board := case_board.global_transform.affine_inverse()
	for target in _targets:
		_case_parents.append(target.get_parent_node_3d())
		_case_poses.append(target.transform)
		_board_poses.append(world_to_board * target.global_transform)
	tick()


func is_on_bench() -> bool:
	return not _game.installed.has(&"board") and _carrier == null


func tick() -> void:
	var on_source: bool = not _game.installed.has(&"board")
	if on_source == _attached:
		return
	_attached = on_source
	for i in _targets.size():
		var parent := _source_board if on_source else _case_parents[i]
		_targets[i].reparent(parent, false)
		_targets[i].transform = _board_poses[i] if on_source else _case_poses[i]


## Supply an empty item at the grabbed board pose, after hiding the pickup visual.
func begin_board_carry(item: Node3D) -> void:
	if not is_on_bench():
		return
	tick()
	_source_parent = _source_board.get_parent_node_3d()
	_source_pose = _source_board.transform
	_carrier = item
	_source_board.reparent(item, false)
	_source_board.transform = Transform3D.IDENTITY
	_source_board.show()


## Snapshot the visible structures at pickup now that they share the carrier frame.
func carry_collision_volumes(collision: Collision) -> Array[Collision.Volume]:
	var inverse := _carrier.global_transform.affine_inverse()
	var volumes: Array[Collision.Volume] = []
	for part_name: StringName in CARRY_HULLS:
		var sink := _source_board.get_node(NodePath(part_name)) as MeshInstance3D
		if not _heat_sink_hulls.has(sink.mesh):
			_heat_sink_hulls[sink.mesh] = sink.mesh.create_convex_shape(true, false)
		var extent := sink.get_aabb().get_center().length() + sink.get_aabb().size.length() * 0.5
		volumes.append(Collision.Volume.new(_heat_sink_hulls[sink.mesh], inverse * sink.global_transform, extent))
	for part_name: StringName in CARRY_BOXES:
		_add_group_box(volumes, _source_board.get_node(NodePath(part_name)), inverse, collision)
	for child in _source_board.get_children():
		if child.name in [&"AM5LoadPlate", &"M2CaptiveCover", &"PCIe1Latch"] or child.has_meta(&"end_index"):
			_add_group_box(volumes, child, inverse, collision)
	for id in BENCH_PARTS:
		_add_group_box(volumes, _game.slot_nodes[id].model, inverse, collision)
	_add_group_box(volumes, _game.latch_model, inverse, collision)
	_add_group_box(volumes, _game.ssd_lock, inverse, collision)
	return volumes


func _add_group_box(volumes: Array[Collision.Volume], piece: Node3D, inverse: Transform3D, collision: Collision) -> void:
	if not _carrier.is_ancestor_of(piece) or not piece.is_visible_in_tree():
		return
	var boxes: Array = [collision.box(piece.get_aabb())] if piece is MeshInstance3D else collision.model_boxes(piece)
	for volume: Collision.Volume in boxes:
		var extent := (volume.shape as BoxShape3D).size.length() * 0.5
		volumes.append(Collision.Volume.new(volume.shape, inverse * piece.global_transform * volume.local, extent))


## Detach the persistent board before the session frees the temporary hand item.
func finish_board_carry() -> void:
	if _carrier == null:
		return
	_source_board.reparent(_source_parent, false)
	_source_board.transform = _source_pose
	_source_board.visible = not _game.installed.has(&"board")
	_carrier = null
	_source_parent = null
