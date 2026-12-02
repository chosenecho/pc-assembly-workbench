extends RefCounted
## Read the physical result of a numbered assembly step. The manual separately
## records an explicit inspection for steps 7, 19 and 24.

const CoolerMount := preload("res://assembly/mounts/precision_cooler_mount.gd")
const CABLE_STEPS := [&"board", &"cpu_1", &"cpu_2", &"gpu", &"cpu_fan", &"rear_fan"]


static func done(game: Node3D, step: int) -> bool:
	if not is_instance_valid(game) or not game.training_ready or not game.precision_enabled:
		return false
	var session: Node3D = game.precision
	if not is_instance_valid(session):
		return false
	var installed: Dictionary = game.installed
	var controls: Node3D = session.controls
	var kit: CoolerMount = controls.cooler_mount
	match step:
		7, 8:
			# Seating the CPU proves that the lever was opened, even after relatching.
			return game.cpu_latch_open or installed.has(&"cpu")
		9:
			if installed.has(&"cpu"):
				return true
			if session.part_id != &"cpu" or not session.hand_holds(session.primary):
				return false
			return session.item.global_basis.y.dot(Vector3.UP) > 0.0
		10:
			return installed.has(&"cpu")
		11:
			return installed.has(&"cpu") and not game.cpu_latch_open
		12:
			return session.ram_both_clips_open(&"ram_a") or installed.has(&"ram_a")
		13, 14:
			var dimm := &"ram_a" if step == 13 else &"ram_b"
			return installed.has(dimm) and not session.ram_clip_open(dimm, 0) and not session.ram_clip_open(dimm, 1)
		15:
			# The liner is reachable only after the released cover rests in the cradle.
			return controls.shield_parked or controls.m2_cover.liner_peeled
		16:
			return controls.m2_cover.liner_peeled
		17:
			return session.ssd_socket_engaged or installed.has(&"ssd")
		18:
			return installed.has(&"ssd") and game.ssd_fastened and controls.m2_cover.liner_peeled and controls.shield_replaced
		19:
			return session.standoff_engaged or installed.has(&"standoff")
		20:
			return installed.has(&"standoff")
		21:
			return installed.has(&"board")
		22:
			return installed.has(&"board") and game.occupied_screw_holes.size() == game.screw_targets.size()
		23:
			return game.precision_board_available()
		24:
			# A turn of a stock bracket screw proves the mounting kit work has begun.
			return kit._stock_screws.any(func(s: CoolerMount.Piece) -> bool: return s.turn > 0.0)
		25:
			return kit._all(kit._stock_screws, CoolerMount.State.TRAY) and kit._all(kit._stock_rails, CoolerMount.State.TRAY)
		26:
			return kit._all(kit._spacers, CoolerMount.State.ON_BOARD)
		27:
			# The kit stays assembled if a separate motherboard screw is later loosened.
			return kit._all(kit._bridges, CoolerMount.State.ON_BOARD) and kit._all(kit._kit_screws, CoolerMount.State.FIXED)
		29:
			return controls.paste_applied and (not controls.paste_in_hand() or installed.has(&"cooler"))
		30:
			return installed.has(&"cooler")
		31:
			return session.tools.secured(&"cooler")
		33:
			return installed.has(&"psu")
		34:
			return session.tools.secured(&"psu")
		35:
			return session.tools.secured(&"fan")
		37:
			return installed.has(&"gpu") and not session.pcie_clip_open
		38:
			return session.tools.secured(&"gpu")
		51:
			return game.powered
	if step >= 39 and step <= 44:
		return game.connected.has(CABLE_STEPS[step - 39])
	return false
