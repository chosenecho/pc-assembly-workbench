extends RefCounted
## Intersect the shipped triangles in millimetres, expressed in the mating part's frame.
## Scene positions remain in metres. Cache the BVH across rays and instances of a mesh.
var triangles := {}

func hit(piece: MeshInstance3D, frame: Node3D, start_mm: Vector3, end_mm: Vector3) -> Variant:
	if not triangles.has(piece.mesh):
		var tree := TriangleMesh.new()
		var scale_to_mm := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 1000.0), Vector3.ZERO)
		tree.create_from_faces(scale_to_mm * piece.mesh.get_faces())
		triangles[piece.mesh] = tree
	var to_mesh := piece.global_transform.affine_inverse() * frame.global_transform
	var start := (to_mesh * (start_mm * 0.001)) * 1000.0
	var end := (to_mesh * (end_mm * 0.001)) * 1000.0
	var result: Dictionary = triangles[piece.mesh].intersect_segment(start, end)
	if result.is_empty():
		return null
	return (to_mesh.affine_inverse() * (result.position * 0.001)) * 1000.0

func coordinate(piece: MeshInstance3D, frame: Node3D, start_mm: Vector3, end_mm: Vector3, axis: int) -> float:
	var point: Variant = hit(piece, frame, start_mm, end_mm)
	return NAN if point == null else point[axis]
