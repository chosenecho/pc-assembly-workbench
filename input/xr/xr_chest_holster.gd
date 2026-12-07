extends Node3D
## Head-yaw-aligned PCVR chest holster for the electric screwdriver.
## Positioned ~0.28 m below the HMD and ~0.16 m forward along horizontal yaw
## (ignoring head pitch/roll so looking down at the bench never swings it away).
## Either left or right hand can reach, grab, operate, and dock the screwdriver.

const VERTICAL_OFFSET := -0.28
const FORWARD_OFFSET := 0.16
const MIN_WORLD_Y := 0.90
const DOCK_RADIUS := 0.14
const PICK_RADIUS := 0.085

var _ring_mesh: MeshInstance3D
var _led_mat: StandardMaterial3D
var _docked := false


func _init() -> void:
	name = "XRChestHolster"


func setup() -> void:
	var collar := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.015
	torus.outer_radius = 0.023
	torus.rings = 20
	torus.ring_segments = 10
	collar.mesh = torus
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color("2b363e")
	body_mat.metallic = 0.65
	body_mat.roughness = 0.42
	collar.material_override = body_mat
	collar.rotation.x = PI * 0.5
	add_child(collar)

	_ring_mesh = MeshInstance3D.new()
	var led := TorusMesh.new()
	led.inner_radius = 0.022
	led.outer_radius = 0.0255
	led.rings = 20
	led.ring_segments = 8
	_ring_mesh.mesh = led
	_led_mat = StandardMaterial3D.new()
	_led_mat.albedo_color = Color("4da6b8")
	_led_mat.emission_enabled = true
	_led_mat.emission = Color("3ad2e6")
	_led_mat.emission_energy_multiplier = 0.35
	_ring_mesh.material_override = _led_mat
	_ring_mesh.rotation.x = PI * 0.5
	add_child(_ring_mesh)


func update_from_head(head_global: Transform3D) -> void:
	if not head_global.is_finite():
		return
	var forward := -head_global.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	else:
		forward = forward.normalized()
	var pos := head_global.origin + Vector3(0.0, VERTICAL_OFFSET, 0.0) + forward * FORWARD_OFFSET
	pos.y = maxf(pos.y, MIN_WORLD_Y)
	var basis := Basis.looking_at(forward, Vector3.UP)
	global_transform = Transform3D(basis, pos)


## World transform for the docked electric screwdriver: angled comfortably across the chest
## with the bit pointing diagonally downward so both left and right hands can grip naturally.
func holster_driver_transform() -> Transform3D:
	var local_rot := Basis(Vector3.FORWARD, deg_to_rad(-28.0)) * Basis(Vector3.RIGHT, deg_to_rad(-55.0))
	return Transform3D((global_basis * local_rot).orthonormalized(), global_position)


func is_within_dock_zone(world_pos: Vector3) -> bool:
	return global_position.distance_to(world_pos) <= DOCK_RADIUS


func is_within_pick_zone(world_pos: Vector3) -> bool:
	return global_position.distance_to(world_pos) <= PICK_RADIUS


func set_docked(docked: bool) -> void:
	if _docked == docked:
		return
	_docked = docked
	if _led_mat != null:
		_led_mat.emission = Color("5fe7ff") if docked else Color("356572")
		_led_mat.emission_energy_multiplier = 0.95 if docked else 0.25
