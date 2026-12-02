extends SceneTree

var issues: Array[String] = []
var joint_count := 0
var tip_count := 0

func check(ok: bool, why: String) -> void:
	if not ok: issues.append(why)

func import_file(path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK: return null
	return doc.generate_scene(state) as Node3D

func marker(tree: Node3D, suffix: String) -> Node3D:
	return tree.find_child('*__' + suffix, true, false) as Node3D

func test_glove(tree: Node3D, side: String) -> void:
	var thumb := marker(tree, 'Thumb_tip')
	if thumb == null: issues.append(side + ' thumb missing'); return
	check(thumb.global_position.x * (1.0 if side=='l' else -1.0) > .04, side + ' handedness')
	var debug_distances := []
	for finger in ['Thumb','Index','Middle','Ring','Little']:
		var tags := ['CMC','MCP','IP'] if finger=='Thumb' else ['MCP','PIP','DIP']
		var tip := marker(tree, finger + '_tip')
		var base := marker(tree, finger + '_' + tags[0])
		var other := marker(tree, 'Middle_tip' if finger=='Index' else 'Index_tip')
		if tip == null or base == null: issues.append(side + finger + ' landmarks missing'); continue
		var initial := tip.global_position
		var original_chord := initial.distance_to(base.global_position)
		var sibling := other.global_position; var prior := base
		for tag in tags:
			var joint := marker(tree,finger+'_'+tag)
			if joint==null: issues.append(side + finger + tag + ' missing'); continue
			if joint != base: check(joint.get_parent()==prior, side+finger+tag+' broken chain')
			var neutral := joint.transform;var before := tip.global_position
			joint.rotate_object_local(Vector3.RIGHT,deg_to_rad(-18.0))
			check(tip.global_position.distance_to(before)>.003,side+finger+tag+' immobile tip')
			check(other.global_position.distance_to(sibling)<.00001,side+finger+' sibling moved')
			joint.transform=neutral;prior=joint;joint_count+=1
		var neutral_poses: Array[Transform3D] = []
		for tag in tags:
			var j := marker(tree, finger+'_'+tag);neutral_poses.append(j.transform);j.rotate_object_local(Vector3.RIGHT,deg_to_rad(-30.0))
		var final := tip.global_position
		check(final.y < initial.y-.018 and final.distance_to(base.global_position)<original_chord-.002, side+finger+' did not curl toward palm')
		debug_distances.append([finger,snappedf(1000*(initial.y-final.y),.1)]);tip_count+=1
		for k in range(3): marker(tree,finger+'_'+tags[k]).transform=neutral_poses[k]
	print('GLOVE ',side,' palmward_mm=',debug_distances)

func _initialize() -> void:
	call_deferred('run')

func run() -> void:
	var base := ProjectSettings.globalize_path('res://../')
	var manifest: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(base.path_join('manifest.json')))
	var total := 0
	for asset in manifest.assets:
		var tree := import_file(base.path_join(asset.file))
		if tree==null: issues.append(asset.id+' import');continue
		root.add_child(tree);check(tree.find_children('*','MeshInstance3D',true,false).size()>0,asset.id+' empty')
		if asset.id.begins_with('service-glove-'):test_glove(tree,asset.id.right(1))
		if asset.id=='post-monitor-stand':check(absf(marker(tree,'Stand_display_origin').position.y-.294)<.0001,'stand mating height')
		root.remove_child(tree);tree.free();total+=1
	print('IMPORTS ',total,' JOINTS ',joint_count,' FINGERS ',tip_count,' ISSUES ',issues)
	quit(0 if issues.is_empty() and total==8 and joint_count==30 and tip_count==10 else 1)
