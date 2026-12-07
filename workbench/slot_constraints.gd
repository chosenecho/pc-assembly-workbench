extends RefCounted
## P3 Hardcore Mechanical Slot Constraints:
## - True micro-chamfer acceptance (< 3 mm lateral error & < 5 deg angular error) — zero wide auto-snap
## - Physical keying-notch hard stop (reversed DDR5 / GPU / CPU is blocked solid)
## - Single-axis damped rail + mechanical interference force threshold (12~18 N click-in seating)
## - M.2 SSD 15..30 deg angled insertion + 15 deg unloaded spring pop-up when tail latch is open
## - Twin-tower cooler alternating spring-screw cant & leveling calculation
## - Motherboard 9-standoff hole alignment thread-catch gate

enum EvalStatus {
	FREE_AIR,
	KEY_BLOCKED,
	PRECONDITION_BLOCKED,
	MISALIGNED_HARD_STOP,
	GUIDED_RAIL,
	SEATED_LOCKED,
}

const MAX_CHAMFER_POS_ERR := 0.003 # 3.0 mm micro-chamfer
const MAX_CHAMFER_ANGLE_DEG := 5.0 # 5.0 deg micro-chamfer
const M2_SPRING_REST_DEG := 15.0
const M2_HOLD_FLAT_FORCE_N := 5.0
const M2_INSERT_MIN_DEG := 15.0
const M2_INSERT_MAX_DEG := 30.0

const SLOT_SPECS := {
	&"ram_a": {"pos_tol": 0.003, "deg_tol": 5.0, "seat_force_n": 14.0, "max_force_n": 60.0, "key_axis": Vector3.BACK, "insert_axis": Vector3.UP, "travel": 0.007},
	&"ram_b": {"pos_tol": 0.003, "deg_tol": 5.0, "seat_force_n": 14.0, "max_force_n": 60.0, "key_axis": Vector3.BACK, "insert_axis": Vector3.UP, "travel": 0.007},
	&"gpu": {"pos_tol": 0.003, "deg_tol": 5.0, "seat_force_n": 16.0, "max_force_n": 65.0, "key_axis": Vector3.RIGHT, "insert_axis": Vector3.UP, "travel": 0.009},
	&"cpu": {"pos_tol": 0.0025, "deg_tol": 4.0, "seat_force_n": 0.0, "max_force_n": 8.0, "key_axis": Vector3.RIGHT, "insert_axis": Vector3.UP, "travel": 0.003},
	&"ssd": {"pos_tol": 0.003, "deg_tol": 5.0, "seat_force_n": 5.0, "max_force_n": 30.0, "key_axis": Vector3.RIGHT, "insert_axis": Vector3.RIGHT, "travel": 0.004},
	&"board": {"pos_tol": 0.003, "deg_tol": 4.0, "seat_force_n": 2.0, "max_force_n": 40.0, "key_axis": Vector3.RIGHT, "insert_axis": Vector3.UP, "travel": 0.0025},
	&"cooler": {"pos_tol": 0.003, "deg_tol": 4.5, "seat_force_n": 4.0, "max_force_n": 50.0, "key_axis": Vector3.RIGHT, "insert_axis": Vector3.UP, "travel": 0.009},
	&"psu": {"pos_tol": 0.003, "deg_tol": 5.0, "seat_force_n": 6.0, "max_force_n": 80.0, "key_axis": Vector3.LEFT, "insert_axis": Vector3.LEFT, "travel": 0.018},
}

var m2_spring_angle_deg: float = 0.0
var cooler_base_cant_deg: float = 0.0


static func rotation_error_deg(a: Basis, b: Basis) -> float:
	return rad_to_deg(a.orthonormalized().get_rotation_quaternion().angle_to(b.orthonormalized().get_rotation_quaternion()))


## Evaluate a candidate part pose against its target slot mount using strict micro-chamfer + keying + force thresholds.
func evaluate_insertion(
	part_id: StringName,
	part_tf: Transform3D,
	mount_tf: Transform3D,
	press_force_n: float,
	preconditions := {}
) -> Dictionary:
	if not SLOT_SPECS.has(part_id):
		return {"status": EvalStatus.FREE_AIR, "message": "", "lateral_mm": 999.0, "angle_deg": 180.0, "rail_progress": 0.0}

	var spec: Dictionary = SLOT_SPECS[part_id]
	var axis := (mount_tf.basis * (spec.insert_axis as Vector3)).normalized()
	var delta := part_tf.origin - mount_tf.origin
	var along := delta.dot(axis)
	var lateral := delta.slide(axis).length()
	var lateral_mm := lateral * 1000.0

	if delta.length() > 0.045:
		return {"status": EvalStatus.FREE_AIR, "message": "", "lateral_mm": lateral_mm, "angle_deg": rotation_error_deg(part_tf.basis, mount_tf.basis), "rail_progress": 0.0}

	# 1. Precondition gates (open clips, removed PCIe covers, open AM5 latch)
	if part_id in [&"ram_a", &"ram_b"] and not bool(preconditions.get("clips_open", true)):
		return {"status": EvalStatus.PRECONDITION_BLOCKED, "message": "DIMM 两侧卡扣未打开，插槽口被卡扣机械阻挡。", "lateral_mm": lateral_mm, "angle_deg": 0.0, "rail_progress": 0.0}
	if part_id == &"gpu":
		if not bool(preconditions.get("pcie_covers_removed", true)):
			return {"status": EvalStatus.PRECONDITION_BLOCKED, "message": "机箱后部双槽 PCIe 挡片未拆，物理顶住显卡金属舌片！", "lateral_mm": lateral_mm, "angle_deg": 0.0, "rail_progress": 0.0}
		if not bool(preconditions.get("pcie_clip_open", true)):
			return {"status": EvalStatus.PRECONDITION_BLOCKED, "message": "PCI_E1 尾端锁扣未拨开，显卡无法下压到底。", "lateral_mm": lateral_mm, "angle_deg": 0.0, "rail_progress": 0.0}
	if part_id == &"cpu" and not bool(preconditions.get("am5_latch_open", true)):
		return {"status": EvalStatus.PRECONDITION_BLOCKED, "message": "AM5 压杆扣盖未掀开，CPU 无法落座。", "lateral_mm": lateral_mm, "angle_deg": 0.0, "rail_progress": 0.0}

	# 2. M.2 SSD angled 15..30 deg insertion special path
	if part_id == &"ssd":
		var local_tf := mount_tf.affine_inverse() * part_tf
		var tilt_deg := rad_to_deg(atan2(local_tf.basis.x.y, local_tf.basis.x.x))
		if bool(preconditions.get("ssd_engaged", false)):
			# Already engaged in M.2 mouth: compute spring pop-up vs pressed flat
			if bool(preconditions.get("ssd_fastened", false)):
				m2_spring_angle_deg = 0.0
				return {"status": EvalStatus.SEATED_LOCKED, "message": "M.2 锁扣已压紧贴平。", "lateral_mm": lateral_mm, "angle_deg": 0.0, "rail_progress": 1.0, "spring_angle_deg": 0.0}
			if press_force_n >= M2_HOLD_FLAT_FORCE_N:
				m2_spring_angle_deg = 0.0
				return {"status": EvalStatus.GUIDED_RAIL, "message": "M.2 尾端已压平，保持下压并旋合尾端锁扣。", "lateral_mm": lateral_mm, "angle_deg": 0.0, "rail_progress": 1.0, "spring_angle_deg": 0.0}
			# Unloaded M.2 socket spring pushes tail back up to 15 deg!
			m2_spring_angle_deg = M2_SPRING_REST_DEG
			return {"status": EvalStatus.GUIDED_RAIL, "message": "M.2 尾端未锁紧，插槽弹片将尾端自然顶起约 15°。", "lateral_mm": lateral_mm, "angle_deg": M2_SPRING_REST_DEG, "rail_progress": 0.5, "spring_angle_deg": M2_SPRING_REST_DEG}
		if lateral > float(spec.pos_tol):
			return {"status": EvalStatus.MISALIGNED_HARD_STOP, "message": "M.2 金手指未对准接口（偏差 %.1f mm > 3.0 mm）。" % lateral_mm, "lateral_mm": lateral_mm, "angle_deg": tilt_deg, "rail_progress": 0.0}
		if tilt_deg < M2_INSERT_MIN_DEG or tilt_deg > M2_INSERT_MAX_DEG:
			return {"status": EvalStatus.MISALIGNED_HARD_STOP, "message": "M.2 需以 15°~30° 斜角插入接口（当前 %.1f°）。" % tilt_deg, "lateral_mm": lateral_mm, "angle_deg": tilt_deg, "rail_progress": 0.0}
		return {"status": EvalStatus.GUIDED_RAIL, "message": "M.2 金手指已斜角切入接口，可继续推入并压平尾端。", "lateral_mm": lateral_mm, "angle_deg": tilt_deg, "rail_progress": 0.7}

	# 3. Physical Keying-Notch Hard Stop (reversed orientation is blocked solid!)
	var key_vec: Vector3 = spec.key_axis
	var part_key := (part_tf.basis * key_vec).normalized()
	var mount_key := (mount_tf.basis * key_vec).normalized()
	var angle_deg := rotation_error_deg(part_tf.basis, mount_tf.basis)
	if part_key.dot(mount_key) < 0.0:
		return {
			"status": EvalStatus.KEY_BLOCKED,
			"message": "防呆缺口反向！物理防呆凸键已顶死，请按 R 旋转 180° 后再入槽。",
			"lateral_mm": lateral_mm,
			"angle_deg": angle_deg,
			"rail_progress": 0.0,
		}

	# 4. Strict Micro-Chamfer Gate (< 3.0 mm lateral & < 5.0 deg angle) — zero wide auto-snap
	if lateral > float(spec.pos_tol) or angle_deg > float(spec.deg_tol):
		return {
			"status": EvalStatus.MISALIGNED_HARD_STOP,
			"message": "对位偏差过大（位置 %.1f mm / 角度 %.1f°），请按住 Alt 0.25x 微操对准至 <3mm & <5°。" % [lateral_mm, angle_deg],
			"lateral_mm": lateral_mm,
			"angle_deg": angle_deg,
			"rail_progress": 0.0,
		}

	# 5. Inside Micro-Chamfer Rail: check mechanical interference force threshold!
	var travel := float(spec.travel)
	var progress := clampf((travel - maxf(along, 0.0)) / maxf(travel, 0.001), 0.0, 1.0)
	var needed_n := float(spec.seat_force_n)
	var max_n := float(spec.max_force_n)

	if part_id == &"cpu" and press_force_n > max_n:
		return {
			"status": EvalStatus.MISALIGNED_HARD_STOP,
			"message": "AM5 为零插拔力插座！请轻放落座，切勿用力下压（当前 %.1f N > %.1f N）。" % [press_force_n, max_n],
			"lateral_mm": lateral_mm,
			"angle_deg": angle_deg,
			"rail_progress": progress,
		}

	if along <= 0.0015 and press_force_n >= needed_n:
		return {
			"status": EvalStatus.SEATED_LOCKED,
			"message": "越过卡扣弹片阻力（%.1f N），咔嗒到位锁止！" % press_force_n,
			"lateral_mm": lateral_mm,
			"angle_deg": angle_deg,
			"rail_progress": 1.0,
		}

	return {
		"status": EvalStatus.GUIDED_RAIL,
		"message": "已进入单轴微导角轨道（进度 %d%%），向下滚轮施压 ≥ %.0f N 越过阻力锁入（当前 %.1f N）。" % [roundi(progress * 100.0), needed_n, press_force_n],
		"lateral_mm": lateral_mm,
		"angle_deg": angle_deg,
		"rail_progress": progress,
		"required_force_n": needed_n,
	}


## Check if motherboard standoffs & screw holes are aligned within thread-catch tolerance (< 3 mm & < 4 deg).
func is_board_hole_aligned(board_tf: Transform3D, mount_tf: Transform3D) -> bool:
	var lateral := (board_tf.origin - mount_tf.origin).slide(mount_tf.basis.y).length()
	var angle_deg := rotation_error_deg(board_tf.basis, mount_tf.basis)
	return lateral <= MAX_CHAMFER_POS_ERR and angle_deg <= 4.0


## Evaluate NH-D15S twin-tower alternating spring screw balance.
func evaluate_cooler_alternating_clamp(depth_left: float, depth_right: float, travel: float) -> Dictionary:
	var t := maxf(travel, 0.0001)
	var diff_ratio := absf(depth_left - depth_right) / t
	cooler_base_cant_deg = clampf(((depth_left - depth_right) / t) * 7.5, -7.5, 7.5)
	var cant_blocked := diff_ratio > 0.35
	var evenly_seated := depth_left >= t - 0.0004 and depth_right >= t - 0.0004 and not cant_blocked
	return {
		"cant_deg": cooler_base_cant_deg,
		"diff_ratio": diff_ratio,
		"cant_blocked": cant_blocked,
		"evenly_seated": evenly_seated,
		"message": "单侧弹簧螺丝拧得过深导致散热塔倾斜 %.1f°，请换另一侧交替拧紧！" % absf(cooler_base_cant_deg) if cant_blocked else (
			"双塔铜底已交替均匀压平锁紧。" if evenly_seated else "双侧弹簧螺丝平衡良好。"
		),
	}
