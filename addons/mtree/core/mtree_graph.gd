@tool
class_name MTreeGraph
extends Resource
## Data model of an MTree node graph (what Blender stores in the node tree).
## nodes:       [{id:int, type:String, pos:Vector2, params:Dictionary}]
## connections: [{from:int, to:int, to_param:String}]   to_param == "" -> tree link, otherwise property link
## Tree links go Mesher -> Trunk -> (Branch | Growth | Radius Override)*; the order of links from one
## node is the execution order of its children (same as the Blender add-on).

@export var nodes: Array = []
@export var connections: Array = []
@export var next_id: int = 1
@export var format_version: int = 1


# ---------------------------------------------------------------- creation
static func create_default() -> MTreeGraph:
	return create_from_template("")


## template_id: "" (plain defaults) or one of MTreeSchema.PRESETS["TreeTemplates"] ids (OAK, PINE, WILLOW).
static func create_from_template(template_id: String) -> MTreeGraph:
	var g := MTreeGraph.new()
	var presets: Dictionary = MTreeSchema.PRESETS
	var trunk_over: Dictionary = {}
	var branch_over: Dictionary = {}
	if template_id != "":
		trunk_over = _merge(presets["DefaultTrunk"], presets["Trunk"].get(template_id, {}))
		branch_over = _merge(presets["DefaultBranch"], presets["Branch"].get(template_id, {}))
	var mesher := g.add_node("Mesher", Vector2(0, 0))
	var trunk := g.add_node("Trunk", Vector2(340, 0), trunk_over)
	var branch := g.add_node("Branch", Vector2(700, 0), branch_over)
	g.connect_nodes(mesher, trunk)
	g.connect_nodes(trunk, branch)
	if template_id != "" and presets["SubBranch"].has(template_id):
		var sub_over: Dictionary = _merge(presets["DefaultBranch"], presets["SubBranch"][template_id])
		var sub := g.add_node("Branch", Vector2(1060, 0), sub_over)
		g.connect_nodes(branch, sub)
	return g


static func _merge(a: Dictionary, b: Dictionary) -> Dictionary:
	var out: Dictionary = a.duplicate()
	for k in b:
		out[k] = b[k]
	return out


static func _coerce(kind: String, v: Variant) -> Variant:
	match kind:
		"float", "property":
			return float(v)
		"int", "enum":
			return int(v)
		"bool":
			return bool(v)
	return v


static func get_param_def(type: String, pname: String) -> Dictionary:
	for p in MTreeSchema.NODES[type]["params"]:
		if p["name"] == pname:
			return p
	return {}


static func default_params(type: String) -> Dictionary:
	var out: Dictionary = {}
	for p in MTreeSchema.NODES[type]["params"]:
		var d: Variant = p["default"]
		if p.get("random_default", false):
			d = randi_range(0, 1000)
		out[p["name"]] = _coerce(p["kind"], d)
	return out


# ---------------------------------------------------------------- nodes
func add_node(type: String, pos: Vector2 = Vector2.ZERO, overrides: Dictionary = {}) -> int:
	assert(MTreeSchema.NODES.has(type))
	if type == "Mesher" and find_mesher() != -1:
		return find_mesher()
	var params := default_params(type)
	for k in overrides:
		var pd := get_param_def(type, k)
		if not pd.is_empty():
			params[k] = _coerce(pd["kind"], overrides[k])
	var id := next_id
	next_id += 1
	nodes.append({"id": id, "type": type, "pos": pos, "params": params})
	emit_changed()
	return id


func get_node_data(id: int) -> Dictionary:
	for n in nodes:
		if n["id"] == id:
			return n
	return {}


func remove_node(id: int) -> void:
	for i in range(nodes.size() - 1, -1, -1):
		if nodes[i]["id"] == id:
			nodes.remove_at(i)
	for i in range(connections.size() - 1, -1, -1):
		if connections[i]["from"] == id or connections[i]["to"] == id:
			connections.remove_at(i)
	emit_changed()


func get_param(id: int, pname: String) -> Variant:
	var n := get_node_data(id)
	if n.is_empty():
		return null
	if n["params"].has(pname):
		return n["params"][pname]
	var pd := get_param_def(n["type"], pname)
	return _coerce(pd["kind"], pd["default"]) if not pd.is_empty() else null


func set_param(id: int, pname: String, value: Variant, silent: bool = false) -> void:
	var n := get_node_data(id)
	if n.is_empty():
		return
	var pd := get_param_def(n["type"], pname)
	if pd.is_empty():
		return
	n["params"][pname] = _coerce(pd["kind"], value)
	if not silent:
		emit_changed()


func apply_params(id: int, values: Dictionary) -> void:
	for k in values:
		set_param(id, k, values[k], true)
	emit_changed()


func find_mesher() -> int:
	for n in nodes:
		if n["type"] == "Mesher":
			return n["id"]
	return -1


# ---------------------------------------------------------------- connections
func children_of(id: int) -> Array:
	var out: Array = []
	for c in connections:
		if c["from"] == id and c["to_param"] == "":
			out.append(c["to"])
	return out


func parent_of(id: int) -> int:
	for c in connections:
		if c["to"] == id and c["to_param"] == "":
			return c["from"]
	return -1


func property_source(id: int, pname: String) -> int:
	for c in connections:
		if c["to"] == id and c["to_param"] == pname:
			return c["from"]
	return -1


func _reachable(from_id: int, target: int, depth: int = 0) -> bool:
	if from_id == target:
		return true
	if depth > 512:
		return true
	for c in children_of(from_id):
		if _reachable(c, target, depth + 1):
			return true
	return false


## Returns "" when the link is allowed, otherwise a human readable reason.
func check_connection(from_id: int, to_id: int, to_param: String = "") -> String:
	var a := get_node_data(from_id)
	var b := get_node_data(to_id)
	if a.is_empty() or b.is_empty() or from_id == to_id:
		return "Invalid link"
	var da: Dictionary = MTreeSchema.NODES[a["type"]]
	var db: Dictionary = MTreeSchema.NODES[b["type"]]
	if to_param == "":
		if not da.get("tree_out", false) or not db.get("tree_in", false):
			return "Tree sockets only connect to tree sockets"
		if _reachable(to_id, from_id):
			return "This link would create a loop"
	else:
		if not da.get("prop_out", false):
			return "Only Random/Ramp nodes can drive a property socket"
		var pd := get_param_def(b["type"], to_param)
		if pd.is_empty() or pd["kind"] != "property":
			return "Target socket does not accept a property node"
	return ""


## Adds a link (replacing whatever was linked into the same input). Returns "" or an error text.
func connect_nodes(from_id: int, to_id: int, to_param: String = "") -> String:
	var err := check_connection(from_id, to_id, to_param)
	if err != "":
		return err
	for i in range(connections.size() - 1, -1, -1):
		var c: Dictionary = connections[i]
		if c["to"] == to_id and c["to_param"] == to_param:
			connections.remove_at(i)  # one link per input socket
		elif to_param == "" and c["from"] == from_id and c["to_param"] == "" and get_node_data(from_id)["type"] == "Mesher":
			connections.remove_at(i)  # the mesher drives a single trunk
	connections.append({"from": from_id, "to": to_id, "to_param": to_param})
	emit_changed()
	return ""


func disconnect_nodes(from_id: int, to_id: int, to_param: String = "") -> void:
	for i in range(connections.size() - 1, -1, -1):
		var c: Dictionary = connections[i]
		if c["from"] == from_id and c["to"] == to_id and c["to_param"] == to_param:
			connections.remove_at(i)
	emit_changed()


# ---------------------------------------------------------------- validation + spec
func validate() -> String:
	var m := find_mesher()
	if m == -1:
		return "Add a Tree Mesher node"
	var kids := children_of(m)
	if kids.size() != 1:
		return "Connect the mesher to a Trunk node"
	if get_node_data(kids[0])["type"] != "Trunk":
		return "The mesher must be connected to a Trunk node"
	if _reachable_count(kids[0]) < 0:
		return "Loop detected"
	return ""


func _reachable_count(id: int, depth: int = 0) -> int:
	if depth > 512:
		return -1
	for c in children_of(id):
		if _reachable_count(c, depth + 1) < 0:
			return -1
	return 1


## {"spec": Dictionary, "mesher": Dictionary} ready for MTreeCore.generate_tree()
func build_spec() -> Dictionary:
	var m := find_mesher()
	var trunk: int = children_of(m)[0]
	return {
		"spec": _function_spec(trunk),
		"mesher": {
			"radial_resolution": int(get_param(m, "radial_resolution")),
			"smooth_iterations": int(get_param(m, "smoothness")),
			"attributes": bool(get_param(m, "attributes")),
		},
	}


func _function_spec(id: int) -> Dictionary:
	var n := get_node_data(id)
	var def: Dictionary = MTreeSchema.NODES[n["type"]]
	var params: Dictionary = {}
	for p in def["params"]:
		var pname: String = p["name"]
		var v: Variant = get_param(id, pname)
		if p["kind"] == "property":
			var src := property_source(id, pname)
			if src != -1:
				v = _property_spec(src)
		params[pname] = v
	var children: Array = []
	for c in children_of(id):
		children.append(_function_spec(c))
	return {"type": def["function"], "params": params, "children": children}


func _property_spec(id: int) -> Dictionary:
	var n := get_node_data(id)
	var def: Dictionary = MTreeSchema.NODES[n["type"]]
	var out: Dictionary = {"kind": def["property_kind"]}
	for p in def["params"]:
		out[p["name"]] = float(get_param(id, p["name"]))
	return out


func leaf_params(id: int) -> Dictionary:
	var n := get_node_data(id)
	var out: Dictionary = {}
	for p in MTreeSchema.NODES[n["type"]]["params"]:
		out[p["name"]] = get_param(id, p["name"])
	return out


func nodes_of_type(type: String) -> Array:
	var out: Array = []
	for n in nodes:
		if n["type"] == type:
			out.append(n["id"])
	return out
