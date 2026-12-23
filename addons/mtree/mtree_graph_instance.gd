@tool
class_name MTreeGraphInstance
extends MeshInstance3D
## A procedural tree edited as a node graph in the "MTree" dock. All controls live in the Tree Mesher node.

signal generated(ok: bool, message: String)

const PREVIEW_RESOLUTION := 1.5  # trunk/branch segments per unit while dragging (about 6-7x faster)

@export var graph: MTreeGraph:
	set(value):
		_set_graph(value)
	get:
		return _graph
@export var auto_generate: bool = true
## While a value is being dragged, build a light approximate tree; the full one is built on release.
@export var live_preview: bool = false
@export var threaded: bool = true
@export var generate_on_ready: bool = true
## Editor only: show a preview mesh for every Leaf Shape node next to the tree.
@export var show_leaf_previews: bool = true

var last_message: String = ""
var last_ok: bool = true
var _graph: MTreeGraph
var _interactive: bool = false
var _queued: bool = false
var _busy: bool = false
var _pending: bool = false
var _task: int = -1
var _core: Object
var _worker_result: Dictionary = {}  # written by the worker thread
var _result: Dictionary = {}         # last finished result (main thread only)
var _worker_ms: float = 0.0
var _result_low: bool = false
var _job_low: bool = false
var _mesh: ArrayMesh
var _default_material: StandardMaterial3D


func _validate_property(property: Dictionary) -> void:
	if property.name == "mesh":
		# hidden + not saved: assigning meshes is expensive in the editor and the tree is regenerated anyway
		property.usage = PROPERTY_USAGE_NONE


func _set_graph(value: MTreeGraph) -> void:
	if _graph != null and _graph.changed.is_connected(_on_changed):
		_graph.changed.disconnect(_on_changed)
	_graph = value
	if _graph != null:
		_graph.changed.connect(_on_changed)
	_on_changed()


func _ready() -> void:
	if _graph == null and Engine.is_editor_hint():
		graph = MTreeGraph.create_default()
	if generate_on_ready and _graph != null:
		request_generate()


func _exit_tree() -> void:
	if _busy and _task != -1:
		WorkerThreadPool.wait_for_task_completion(_task)
		_busy = false


func _get_configuration_warnings() -> PackedStringArray:
	var w := PackedStringArray()
	if not MTreeBuilder.native_available():
		w.append("Native library 'MTreeCore' is not loaded for this platform.")
	elif not last_ok:
		w.append(last_message)
	return w


# ------------------------------------------------------------------ generation
## The dock calls this when a drag on a value starts / ends.
func set_interactive(on: bool) -> void:
	_interactive = on
	if not on and live_preview:
		_on_changed()  # build the full-quality tree now that the value is stable


func _on_changed() -> void:
	if not auto_generate or not is_inside_tree() or _queued:
		return
	_queued = true  # not a delay: only merges several changes made in the same frame
	_flush.call_deferred()


func _flush() -> void:
	_queued = false
	request_generate()


func request_generate() -> void:
	if _graph == null or not is_inside_tree():
		return
	if _busy:
		_pending = true  # newest change wins; runs as soon as the current one ends
		return
	_start()


func _start() -> void:
	_pending = false
	if not MTreeBuilder.native_available():
		_report(false, "Native library 'MTreeCore' is not loaded for this platform.")
		return
	var err := _graph.validate()
	if err != "":
		_report(false, err)
		return
	var built := _graph.build_spec()
	_job_low = live_preview and _interactive
	if _job_low:
		var m: Dictionary = built["mesher"]
		m["radial_resolution"] = mini(int(m["radial_resolution"]), 4)
		m["smooth_iterations"] = 0
		m["attributes"] = false
		_lower_quality(built["spec"])
	_core = MTreeBuilder.create_core()
	if threaded:
		_busy = true
		_task = WorkerThreadPool.add_task(_worker.bind(built["spec"], built["mesher"]))
		set_process(true)
	else:
		_worker(built["spec"], built["mesher"])
		_complete()


func _lower_quality(function: Dictionary) -> void:
	var params: Dictionary = function["params"]
	if params.has("resolution"):
		params["resolution"] = minf(float(params["resolution"]), PREVIEW_RESOLUTION)
	for child in function["children"]:
		_lower_quality(child)


func _worker(spec: Dictionary, mesher: Dictionary) -> void:  # worker thread: no scene access
	var t0 := Time.get_ticks_usec()
	_worker_result = _core.generate_tree(spec, mesher)
	_worker_ms = (Time.get_ticks_usec() - t0) / 1000.0


func _process(_delta: float) -> void:
	if _busy and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_busy = false
		set_process(false)
		_complete()
		if _pending:
			_start()


func _complete() -> void:
	if not _worker_result.get("ok", false):
		_report(false, String(_worker_result.get("error", "unknown error")))
		return
	_result = _worker_result
	_result_low = _job_low
	var first := _mesh == null
	if first:
		_mesh = ArrayMesh.new()
	MTreeBuilder.build_mesh(_result, _mesh)  # in place: assigning a new mesh makes the editor rebuild the Inspector
	_mesh.surface_set_material(0, _get_default_material())
	if first or mesh != _mesh:
		mesh = _mesh
	var verts := (_result["vertices"] as PackedVector3Array).size()
	_report(true, "%s%d vertices | %.0f ms" % ["PREVIEW | " if _result_low else "", verts, _worker_ms])
	if Engine.is_editor_hint() and show_leaf_previews and (_has_leaf_previews() or not _graph.nodes_of_type("Leaf").is_empty()):
		_update_leaf_previews()


func _report(ok: bool, message: String) -> void:
	var state_changed := ok != last_ok
	last_ok = ok
	last_message = message
	if state_changed:
		update_configuration_warnings()
	generated.emit(ok, message)


# ------------------------------------------------------------------ bake / export
func _make_static_mesh(with_attributes: bool) -> ArrayMesh:
	if _result.is_empty() or _result_low:
		return null
	var data: Dictionary = _result.duplicate()
	if not with_attributes:
		data.erase("custom0")
		data.erase("custom1")
		data.erase("custom2")
	var baked := MTreeBuilder.build_mesh(data)
	var material: Material = material_override if material_override != null else _get_default_material()
	baked.surface_set_material(0, material)
	return baked


func bake_to(path: String) -> String:
	var baked := _make_static_mesh(true)
	if baked == null:
		return "Generate a full tree first."
	var err := ResourceSaver.save(baked, path)
	return ("Saved %s" % path) if err == OK else ("Save failed (error %d)" % err)


## .glb or .gltf (chosen by the extension). The CUSTOM0-2 shader channels are not part of glTF.
func export_gltf(path: String) -> String:
	var baked := _make_static_mesh(false)
	if baked == null:
		return "Generate a full tree first."
	var root := Node3D.new()
	root.name = "Tree"
	var mi := MeshInstance3D.new()
	mi.name = "TreeMesh"
	mi.mesh = baked
	root.add_child(mi)
	mi.owner = root
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(root, state)
	if err == OK:
		err = doc.write_to_filesystem(state, path)
	root.free()
	return ("Exported %s" % path) if err == OK else ("Export failed (error %d)" % err)


func _get_default_material() -> StandardMaterial3D:
	if _default_material == null:
		_default_material = StandardMaterial3D.new()
		_default_material.albedo_color = Color(0.36, 0.26, 0.17)
		_default_material.roughness = 0.9
	return _default_material


# ------------------------------------------------------------------ Leaf Shape previews
func _has_leaf_previews() -> bool:
	for c in get_children():
		if c.has_meta("mt_leaf_preview"):
			return true
	return false


func _update_leaf_previews() -> void:
	for c in get_children():
		if c.has_meta("mt_leaf_preview"):
			remove_child(c)
			c.queue_free()
	var core := MTreeBuilder.create_core()
	if core == null or _graph == null:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.55, 0.2)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var i := 0
	for id in _graph.nodes_of_type("Leaf"):
		var res: Dictionary = core.generate_leaf(_graph.leaf_params(id))
		if not res.get("ok", false):
			continue
		var m := MTreeBuilder.build_mesh(res)
		m.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.name = "LeafPreview%d" % id
		mi.mesh = m
		mi.set_meta("mt_leaf_preview", true)
		mi.position = Vector3(2.5 + i * 1.2, 1.0, 0)
		add_child(mi)  # no owner: not saved with the scene
		i += 1
