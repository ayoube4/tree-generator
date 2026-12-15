@tool
class_name MTreeBuilder
extends RefCounted
## Runs a graph through the native core and turns the result into ArrayMesh resources.

static func native_available() -> bool:
	return ClassDB.class_exists("MTreeCore")


static func create_core() -> Object:
	if not native_available():
		return null
	return ClassDB.instantiate("MTreeCore")


## -> {ok: bool, error: String, mesh: ArrayMesh, time_ms: float}
static func generate(graph: MTreeGraph) -> Dictionary:
	var out: Dictionary = {"ok": false, "error": "", "mesh": null, "time_ms": 0.0}
	var core := create_core()
	if core == null:
		out["error"] = "Native library 'MTreeCore' not loaded. Build it for this platform (see README) or bake meshes on a desktop."
		return out
	var err := graph.validate()
	if err != "":
		out["error"] = err
		return out
	var built := graph.build_spec()
	var t0 := Time.get_ticks_usec()
	var res: Dictionary = core.generate_tree(built["spec"], built["mesher"])
	out["time_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	if not res.get("ok", false):
		out["error"] = String(res.get("error", "unknown error"))
		return out
	out["mesh"] = build_mesh(res)
	out["ok"] = true
	return out


## -> same shape as generate(), for a Leaf node
static func generate_leaf(graph: MTreeGraph, node_id: int) -> Dictionary:
	var out: Dictionary = {"ok": false, "error": "", "mesh": null, "time_ms": 0.0}
	var core := create_core()
	if core == null:
		out["error"] = "Native library 'MTreeCore' not loaded."
		return out
	var t0 := Time.get_ticks_usec()
	var res: Dictionary = core.generate_leaf(graph.leaf_params(node_id))
	out["time_ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	if not res.get("ok", false):
		out["error"] = String(res.get("error", "unknown error"))
		return out
	out["mesh"] = build_mesh(res)
	out["ok"] = true
	return out


static func build_mesh(res: Dictionary) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = res["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = res["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = res["uvs"]
	arrays[Mesh.ARRAY_INDEX] = res["indices"]
	var flags: int = 0
	if res.has("custom0"):
		# CUSTOM0 = radius, stem_id, hierarchy_depth, branch_extent (leaf: vein_distance)
		# CUSTOM1 = pivot_position.xyz, phyllotaxis_angle      CUSTOM2 = direction.xyz, 0
		arrays[Mesh.ARRAY_CUSTOM0] = res["custom0"]
		arrays[Mesh.ARRAY_CUSTOM1] = res["custom1"]
		arrays[Mesh.ARRAY_CUSTOM2] = res["custom2"]
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return mesh
