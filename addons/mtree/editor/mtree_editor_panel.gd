@tool
class_name MTreeEditorPanel
extends VBoxContainer
## Bottom-panel editor: a GraphEdit whose GraphNodes are generated from MTreeSchema
## (parameters, defaults, min/max, tooltips and groups all come from the original Blender classes).

const TREE_SLOT := 0
const PROP_SLOT := 1
const TREE_COLOR := Color(0.25, 0.75, 0.25)
const PROP_COLOR := Color(0.75, 0.75, 0.75)
const CATEGORY_ORDER := ["Mesher", "Trunk", "Branch", "Modifiers", "Leaf", "Property"]
const PRESET_LABELS := {
	"Trunk": ["OAK", "PINE", "WILLOW"],
	"Branch": ["OAK", "PINE", "WILLOW", "RANDOM"],
	"Growth": ["STRUCTURED", "SPREADING", "WEEPING", "GNARLED"],
}

var graph: MTreeGraph
var instance: MTreeInstance

var _edit: GraphEdit
var _status: Label
var _add_menu: MenuButton
var _template_menu: MenuButton
var _add_types: Array = []
var _template_ids: Array = []
var _pending_template: String = ""
var _confirm: ConfirmationDialog
var _save_token: int = 0


func _init() -> void:
	name = "MTree"
	custom_minimum_size = Vector2(0, 320)
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var bar := HBoxContainer.new()
	add_child(bar)

	_add_menu = MenuButton.new()
	_add_menu.text = "Add Node"
	_add_menu.flat = false
	var popup := _add_menu.get_popup()
	for cat in CATEGORY_ORDER:
		popup.add_separator(cat)
		for type in MTreeSchema.NODES:
			if MTreeSchema.NODES[type]["category"] == cat:
				_add_types.append(type)
				popup.add_item(MTreeSchema.NODES[type]["title"], _add_types.size() - 1)
	popup.id_pressed.connect(_on_add_node)
	bar.add_child(_add_menu)

	_template_menu = MenuButton.new()
	_template_menu.text = "New from Template"
	var tpopup := _template_menu.get_popup()
	tpopup.add_item("Default (Trunk + Branches)", 0)
	_template_ids.append("")
	for t in MTreeSchema.PRESETS["TreeTemplates"]:
		_template_ids.append(t["id"])
		tpopup.add_item(t["label"], _template_ids.size() - 1)
	tpopup.id_pressed.connect(_on_template)
	bar.add_child(_template_menu)

	var gen := Button.new()
	gen.text = "Generate"
	gen.pressed.connect(_on_generate)
	bar.add_child(gen)

	var bake := Button.new()
	bake.text = "Bake Mesh..."
	bake.pressed.connect(_on_bake)
	bar.add_child(bake)

	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	bar.add_child(_status)

	_edit = GraphEdit.new()
	_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_edit.right_disconnects = true
	_edit.show_zoom_label = true
	_edit.connection_request.connect(_on_connection_request)
	_edit.disconnection_request.connect(_on_disconnection_request)
	_edit.delete_nodes_request.connect(_on_delete_nodes)
	add_child(_edit)

	_confirm = ConfirmationDialog.new()
	_confirm.dialog_text = "Replace the current graph with this template?"
	_confirm.confirmed.connect(_apply_pending_template)
	add_child(_confirm)

	if not MTreeBuilder.native_available():
		_set_status("Native MTreeCore library not loaded - build it (README) to preview/generate.", true)


# ------------------------------------------------------------------ target
func set_target(g: MTreeGraph, inst: MTreeInstance = null) -> void:
	if graph != null and graph.changed.is_connected(_on_graph_changed):
		graph.changed.disconnect(_on_graph_changed)
	if instance != null and instance.generated.is_connected(_on_generated):
		instance.generated.disconnect(_on_generated)
	graph = g
	instance = inst
	if graph != null:
		graph.changed.connect(_on_graph_changed)
	if instance != null:
		instance.generated.connect(_on_generated)
	_rebuild()


func _on_generated(ok: bool, message: String) -> void:
	_set_status(message, not ok)


func _on_graph_changed() -> void:
	# persist: external .tres/.res graphs are saved automatically (debounced); scene-embedded ones mark the scene dirty
	if not is_inside_tree():
		return
	_save_token += 1
	var mine := _save_token
	await get_tree().create_timer(1.0).timeout
	if mine != _save_token or graph == null or not is_inside_tree():
		return
	var path := graph.resource_path
	if path != "" and not "::" in path:
		ResourceSaver.save(graph, path)
	elif EditorInterface.has_method("mark_scene_as_unsaved"):
		EditorInterface.call("mark_scene_as_unsaved")


func _set_status(text: String, is_error: bool = false) -> void:
	_status.text = text
	_status.tooltip_text = text
	_status.add_theme_color_override("font_color", Color(1, 0.45, 0.4) if is_error else Color(0.7, 0.9, 0.7))


# ------------------------------------------------------------------ toolbar actions
func _on_add_node(idx: int) -> void:
	if graph == null:
		return
	var type: String = _add_types[idx]
	if type == "Mesher" and graph.find_mesher() != -1:
		_set_status("Only one Tree Mesher is allowed.", true)
		return
	var center := (_edit.scroll_offset + _edit.size * 0.5) / _edit.zoom
	graph.add_node(type, center)
	_rebuild()


func _on_template(idx: int) -> void:
	_pending_template = _template_ids[idx]
	if graph == null:
		return
	_confirm.popup_centered()


func _apply_pending_template() -> void:
	if graph == null:
		return
	var fresh := MTreeGraph.create_from_template(_pending_template)
	graph.nodes = fresh.nodes
	graph.connections = fresh.connections
	graph.next_id = fresh.next_id
	graph.emit_changed()
	_rebuild()


func _on_generate() -> void:
	if graph == null:
		return
	if instance != null:
		instance.generate()
	else:
		var err := graph.validate()
		_set_status(err if err != "" else "Select an MTreeInstance node to preview.", err != "")


func _on_bake() -> void:
	if instance == null or instance.mesh == null:
		_set_status("Generate a tree first (select an MTreeInstance).", true)
		return
	var dlg := EditorFileDialog.new()
	dlg.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	dlg.access = EditorFileDialog.ACCESS_RESOURCES
	dlg.add_filter("*.res, *.tres", "Mesh resource")
	dlg.current_file = "baked_tree.res"
	dlg.file_selected.connect(_on_bake_path.bind(dlg))
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered_ratio(0.5)


func _on_bake_path(path: String, dlg: Node) -> void:
	var e := instance.bake_to(path)
	_set_status(("Baked to %s" % path) if e == OK else ("Bake failed (%d)" % e), e != OK)
	dlg.queue_free()


# ------------------------------------------------------------------ graph <-> GraphEdit
func _rebuild() -> void:
	_edit.clear_connections()
	for c in _edit.get_children():
		if c is GraphNode:
			_edit.remove_child(c)
			c.queue_free()
	if graph == null:
		return
	for nd in graph.nodes:
		_edit.add_child(_create_graph_node(nd))
	_rebuild_connections()
	var err := graph.validate()
	if err != "":
		_set_status(err, true)


func _gn_name(id: int) -> StringName:
	return StringName("n%d" % id)


func _rebuild_connections() -> void:
	_edit.clear_connections()
	for c in graph.connections:
		var from_gn := _edit.get_node_or_null(NodePath(_gn_name(c["from"]))) as GraphNode
		var to_gn := _edit.get_node_or_null(NodePath(_gn_name(c["to"]))) as GraphNode
		if from_gn == null or to_gn == null:
			continue
		var to_port: int = (to_gn.get_meta("in_ports") as Array).find(c["to_param"])
		if to_port >= 0:
			_edit.connect_node(from_gn.name, 0, to_gn.name, to_port)
	for gn in _edit.get_children():
		if gn is GraphNode:
			_refresh_linked_rows(gn)


func _refresh_linked_rows(gn: GraphNode) -> void:
	var id: int = gn.get_meta("mt_id")
	var editors: Dictionary = gn.get_meta("editors")
	for pname in editors:
		var linked := graph.property_source(id, pname) != -1
		(editors[pname] as Control).visible = not linked
	gn.reset_size()


func _create_graph_node(nd: Dictionary) -> GraphNode:
	var id: int = nd["id"]
	var type: String = nd["type"]
	var def: Dictionary = MTreeSchema.NODES[type]
	var gn := GraphNode.new()
	gn.name = _gn_name(id)
	gn.title = def["title"]
	gn.position_offset = nd["pos"]
	gn.set_meta("mt_id", id)
	gn.resizable = false
	var title_style := StyleBoxFlat.new()
	title_style.bg_color = Color(def["color"])
	title_style.set_corner_radius_all(4)
	title_style.content_margin_left = 8
	title_style.content_margin_right = 8
	title_style.content_margin_top = 4
	title_style.content_margin_bottom = 4
	gn.add_theme_stylebox_override("titlebar", title_style)
	gn.add_theme_stylebox_override("titlebar_selected", title_style)
	gn.position_offset_changed.connect(func(): nd["pos"] = gn.position_offset)

	var in_ports: Array = []
	var out_ports: Array = []
	var editors: Dictionary = {}

	# first row: tree / value sockets
	var head := Label.new()
	head.text = "Tree" if (def.get("tree_in", false) or def.get("tree_out", false)) else ("value" if def.get("prop_out", false) else "")
	if head.text != "":
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if not def.get("tree_in", false) else HORIZONTAL_ALIGNMENT_LEFT
		gn.add_child(head)
		var slot := gn.get_child_count() - 1
		var tree_in: bool = def.get("tree_in", false)
		var tree_out: bool = def.get("tree_out", false)
		var prop_out: bool = def.get("prop_out", false)
		gn.set_slot(slot, tree_in, TREE_SLOT, TREE_COLOR, tree_out or prop_out,
			PROP_SLOT if prop_out else TREE_SLOT, PROP_COLOR if prop_out else TREE_COLOR)
		if tree_in:
			in_ports.append("")
		if tree_out or prop_out:
			out_ports.append("tree" if tree_out else "value")

	# preset picker
	if PRESET_LABELS.has(type) or type == "Leaf":
		gn.add_child(_make_preset_row(id, type))

	var last_group := "<none>"
	for p in def["params"]:
		var group: String = p["group"]
		if group != "" and group != last_group:
			var h := Label.new()
			h.text = group
			h.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
			h.add_theme_font_size_override("font_size", 12)
			gn.add_child(h)
			gn.add_child(HSeparator.new())
		last_group = group
		var row := _make_param_row(id, type, p, editors)
		gn.add_child(row)
		if p["kind"] == "property":
			var slot2 := gn.get_child_count() - 1
			gn.set_slot(slot2, true, PROP_SLOT, PROP_COLOR, false, 0, Color.WHITE)
			in_ports.append(p["name"])

	gn.set_meta("in_ports", in_ports)
	gn.set_meta("out_ports", out_ports)
	gn.set_meta("editors", editors)
	return gn


func _make_preset_row(id: int, type: String) -> Control:
	var ob := OptionButton.new()
	ob.add_item("Preset...", 0)
	var ids: Array = []
	if type == "Leaf":
		for key in MTreeSchema.PRESETS["Leaf"]:
			ids.append(key)
	else:
		ids = PRESET_LABELS[type]
	for i in ids.size():
		ob.add_item(String(ids[i]).capitalize(), i + 1)
	ob.item_selected.connect(_on_preset_selected.bind(id, type, ids))
	return ob


func _on_preset_selected(index: int, id: int, type: String, ids: Array) -> void:
	if index <= 0:
		return
	_apply_preset(id, type, String(ids[index - 1]))


func _apply_preset(id: int, type: String, key: String) -> void:
	var P: Dictionary = MTreeSchema.PRESETS
	var values: Dictionary = {}
	match type:
		"Trunk":
			values = MTreeGraph._merge(P["DefaultTrunk"], P["Trunk"].get(key, {}))
		"Branch":
			if key == "RANDOM":
				values = {
					"length": randi_range(5, 15), "branches_density": 0.4 + randi_range(0, 8) / 10.0,
					"start_angle": randi_range(30, 80), "gravity_strength": randi_range(5, 20),
					"up_attraction": 0.1 + randi_range(0, 5) / 10.0, "flatness": randi_range(1, 5) / 10.0,
					"stiffness": 0.05 + randi_range(0, 3) / 10.0,
				}
			else:
				values = P["Branch"].get(key, {})
		"Growth":
			values = P["Growth"].get(key, {})
		"Leaf":
			values = P["Leaf"][key]["params"]
	graph.apply_params(id, values)
	_rebuild()


func _make_param_row(id: int, type: String, p: Dictionary, editors: Dictionary) -> Control:
	var pname: String = p["name"]
	var kind: String = p["kind"]
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = p["label"]
	lbl.custom_minimum_size.x = 130
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if p["desc"] != "":
		lbl.tooltip_text = p["desc"]
		lbl.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(lbl)

	var current: Variant = graph.get_param(id, pname)
	var editor: Control
	match kind:
		"float", "property", "int":
			var sb := SpinBox.new()
			var is_int := kind == "int"
			sb.min_value = float(p["min"]) if p["min"] != null else -1000000.0
			sb.max_value = float(p["max"]) if p["max"] != null else 1000000.0
			sb.allow_lesser = p["min"] == null
			sb.allow_greater = p["max"] == null
			sb.step = 1.0 if is_int else (0.0001 if (p["min"] != null and float(p["min"]) > 0.0 and float(p["min"]) < 0.001) else 0.001)
			sb.rounded = is_int
			sb.custom_minimum_size.x = 96
			sb.value = float(current)
			sb.tooltip_text = p["desc"]
			sb.value_changed.connect(func(v: float): graph.set_param(id, pname, v))
			editor = sb
		"bool":
			var cb := CheckBox.new()
			cb.button_pressed = bool(current)
			cb.tooltip_text = p["desc"]
			cb.toggled.connect(func(v: bool): graph.set_param(id, pname, v))
			editor = cb
		"enum":
			var ob := OptionButton.new()
			var sel := 0
			for i in (p["options"] as Array).size():
				var opt: Dictionary = p["options"][i]
				ob.add_item(opt["label"], int(opt["value"]))
				ob.set_item_tooltip(i, opt["desc"])
				if int(opt["value"]) == int(current):
					sel = i
			ob.select(sel)
			ob.item_selected.connect(func(i: int): graph.set_param(id, pname, ob.get_item_id(i)))
			editor = ob
		_:
			editor = Label.new()
	row.add_child(editor)
	if kind == "property":
		editors[pname] = editor
	if pname == "seed":
		var dice := Button.new()
		dice.text = "R"
		dice.tooltip_text = "Random seed"
		dice.pressed.connect(_on_dice.bind(editor))
		row.add_child(dice)
	return row


func _on_dice(spin: SpinBox) -> void:
	spin.value = randi_range(0, 10000)


# ------------------------------------------------------------------ GraphEdit signals
func _on_connection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	var a := _edit.get_node_or_null(NodePath(from_node)) as GraphNode
	var b := _edit.get_node_or_null(NodePath(to_node)) as GraphNode
	if a == null or b == null:
		return
	var to_param: String = (b.get_meta("in_ports") as Array)[to_port]
	var err := graph.connect_nodes(a.get_meta("mt_id"), b.get_meta("mt_id"), to_param)
	if err != "":
		_set_status(err, true)
		return
	_rebuild_connections()


func _on_disconnection_request(from_node: StringName, from_port: int, to_node: StringName, to_port: int) -> void:
	var a := _edit.get_node_or_null(NodePath(from_node)) as GraphNode
	var b := _edit.get_node_or_null(NodePath(to_node)) as GraphNode
	if a == null or b == null:
		return
	var to_param: String = (b.get_meta("in_ports") as Array)[to_port]
	graph.disconnect_nodes(a.get_meta("mt_id"), b.get_meta("mt_id"), to_param)
	_rebuild_connections()


func _on_delete_nodes(names: Array) -> void:
	for n in names:
		var gn := _edit.get_node_or_null(NodePath(n)) as GraphNode
		if gn != null:
			graph.remove_node(gn.get_meta("mt_id"))
	_rebuild()
