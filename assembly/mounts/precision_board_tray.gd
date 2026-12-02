extends Node3D

## Use the same board and slot nodes for bench assembly, carrying and case assembly.
const BENCH_PARTS: Array[StringName] = [&"cpu", &"ram_a", &"ram_b", &"ssd"]

var _game: Node3D
var _source_board: Node3D
var _source_parent: Node3D
var _source_pose: Transform3D
var _targets: Array[Node3D] = []
var _case_parents: Array[Node3D] = []
var _case_poses: Array[Transform3D] = []
var _model_poses: Array[Transform3D] = []
var _classic_parts: Array[int] = []
var _board_poses: Array[Transform3D] = []
var _enabled := false
var _attached := false
var _carrier: Node3D


func setup(_session: Node3D, game: Node3D) -> void:
	_game = game
	_source_board = game.source_nodes[&"board"].model
	var case_board: Node3D = game.slot_nodes[&"board"].model
	for id: StringName in BENCH_PARTS:
		# The slot owns both its outline and its model, including the model seating offset.
		_targets.append(game.slot_nodes[id].target)
		_model_poses.append((game.slot_nodes[id].model as Node3D).transform)
	_targets.append(game.latch_target)
	_targets.append(game.ssd_lock)
	var world_to_board := case_board.global_transform.affine_inverse()
	for target in _targets:
		_case_parents.append(target.get_parent_node_3d())
		_case_poses.append(target.transform)
		_board_poses.append(world_to_board * target.global_transform)


func set_enabled(enabled: bool) -> void:
	if _enabled == enabled:
		return
	if not enabled:
		finish_board_carry()
		if _attached:
			for i in BENCH_PARTS.size():
				if _game.installed.has(BENCH_PARTS[i]):
					_classic_parts.append(i)
	_enabled = enabled
	tick()


func is_on_bench() -> bool:
	return _enabled and not _game.installed.has(&"board") and _carrier == null


func tick() -> void:
	var on_source: bool = _enabled and not _game.installed.has(&"board")
	if on_source != _attached:
		_attached = on_source
		for i in _targets.size():
			var parent := _source_board if on_source else _case_parents[i]
			var pose := _board_poses[i] if on_source else _case_poses[i]
			_place(_targets[i], parent, pose)
	if not _classic_parts.is_empty():
		_sync_classic_parts()


# Classic mode keeps its regular slot targets. A part already seated on an
# off-case board still travels with the board when picked up or returned.
func _sync_classic_parts() -> void:
	var board := _source_board
	if _game.held_part == &"board" and _game.held_model:
		board = _game.held_model
	for index in range(_classic_parts.size() - 1, -1, -1):
		var i := _classic_parts[index]
		var id := BENCH_PARTS[i]
		var restored: bool = _enabled or _game.installed.has(&"board") or not _game.installed.has(id)
		var model: Node3D = _game.slot_nodes[id].model
		var parent := _targets[i] if restored else board
		if model.get_parent() != parent:
			_place(model, parent, _model_poses[i] if restored else _board_poses[i] * _model_poses[i])
		if id == &"ssd" and not _attached:
			# Keep the visible twist-lock and its classic click target together.
			var lock_index := _targets.find(_game.ssd_lock)
			var lock_parent := _case_parents[lock_index] if restored else board
			if _game.ssd_lock.get_parent() != lock_parent:
				_place(_game.ssd_lock, lock_parent, _case_poses[lock_index] if restored else _board_poses[lock_index])
		if restored:
			_classic_parts.remove_at(index)


func _place(node: Node3D, parent: Node3D, pose: Transform3D) -> void:
	if node.get_parent() != parent:
		node.reparent(parent, false)
	node.transform = pose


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


## Detach the persistent board before the session frees the temporary hand item.
func finish_board_carry() -> void:
	if _carrier == null:
		return
	_source_board.reparent(_source_parent, false)
	_source_board.transform = _source_pose
	_source_board.visible = not _game.installed.has(&"board")
	_carrier = null
	_source_parent = null
