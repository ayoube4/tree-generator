@tool
class_name MTreeInstance
extends MeshInstance3D
## Drop this node in a scene, give it a graph (edited in the "MTree" bottom panel) and it generates the tree mesh.
## Works at runtime too (needs the native library for the target platform) or bake the mesh to a .res and ship that.

signal generated(ok: bool, message: String)

@export var graph: MTreeGraph:
	set(value):
		_set_graph(value)
	get:
		return _graph
@export var auto_generate: bool = true
@export var generate_on_ready: bool = true
## Editor only: show a preview mesh for every Leaf Shape node, next to the tree.
@export var show_leaf_previews: bool = true
## Tick to regenerate now.
@export var generate_now: bool = false:
	set(value):
		if value and is_inside_tree():
			generate()

var last_error: String = ""
var last_time_ms: float = 0.0
var _graph: MTreeGraph
var _token: int = 0
var _default_material: StandardMaterial3D


func _set_graph(value: MTreeGraph) -> void:
	if _graph != null and _graph.changed.is_connected(_on_graph_changed):
		_graph.changed.disconnect(_on_graph_changed)
	_graph = value
	if _graph != null:
		_graph.changed.connect(_on_graph_changed)
	if is_inside_tree():
		_on_graph_changed()


func _ready() -> void:
	if _graph == null and Engine.is_editor_hint():
		graph = MTreeGraph.create_default()
	if generate_on_ready and _graph != null:
		generate()


func _on_graph_changed() -> void:
	if not auto_generate or not is_inside_tree() or _graph == null:
		return
	_token += 1
	var mine := _token
	await get_tree().create_timer(0.3).timeout
	if mine == _token and is_inside_tree():
		generate()


func generate() -> bool:
	if _graph == null:
		return false
	var res := MTreeBuilder.generate(_graph)
	last_time_ms = res["time_ms"]
	if res["ok"]:
		var m: ArrayMesh = res["mesh"]
		m.surface_set_material(0, _get_default_material())
		mesh = m
		last_error = ""
		generated.emit(true, "Generated in %.0f ms (%d vertices)" % [last_time_ms, _vertex_count(m)])
	else:
		last_error = res["error"]
		generated.emit(false, last_error)
	if Engine.is_editor_hint() and show_leaf_previews:
		_update_leaf_previews()
	return res["ok"]


func get_leaf_mesh(node_id: int) -> ArrayMesh:
	var r := MTreeBuilder.generate_leaf(_graph, node_id)
	return r["mesh"] if r["ok"] else null


## Saves the current mesh (with its material) as a resource you can ship without the native library.
func bake_to(path: String) -> Error:
	if mesh == null:
		return ERR_UNCONFIGURED
	return ResourceSaver.save(mesh, path)


func _vertex_count(m: ArrayMesh) -> int:
	var arr := m.surface_get_arrays(0)
	return (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()


func _get_default_material() -> StandardMaterial3D:
	if _default_material == null:
		_default_material = StandardMaterial3D.new()
		_default_material.albedo_color = Color(0.36, 0.26, 0.17)
		_default_material.roughness = 0.9
	return _default_material


func _update_leaf_previews() -> void:
	for c in get_children():
		if c.has_meta("mt_leaf_preview"):
			remove_child(c)
			c.queue_free()
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(0.3, 0.55, 0.2)
	leaf_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var i := 0
	for id in _graph.nodes_of_type("Leaf"):
		var m := get_leaf_mesh(id)
		if m == null:
			continue
		m.surface_set_material(0, leaf_mat)
		var mi := MeshInstance3D.new()
		mi.name = "LeafPreview%d" % id
		mi.mesh = m
		mi.set_meta("mt_leaf_preview", true)
		mi.position = Vector3(2.5 + i * 1.2, 1.0, 0)
		add_child(mi)  # no owner: not saved with the scene
		i += 1
