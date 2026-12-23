@tool
class_name MTreeEditorPanel
extends VBoxContainer
## The "MTree" dock: a GraphEdit whose nodes are generated from MTreeSchema
## (parameters, defaults, min/max, tooltips and groups come from the original Blender classes).

signal focus_toggled(on: bool)

const TREE_SLOT := 0
const PROP_SLOT := 1
const TREE_COLOR := Color(0.25, 0.75, 0.25)
const PROP_COLOR := Color(0.75, 0.75, 0.75)
const CATEGORY_ORDER := ["Trunk", "Branch", "Modifiers", "Leaf", "Property"]
const BUILTIN_PRESETS := {
	"Trunk": ["OAK", "PINE", "WILLOW"],
	"Branch": ["OAK", "PINE", "WILLOW", "RANDOM"],
	"Growth": ["STRUCTURED", "SPREADING", "WEEPING", "GNARLED"],
	"Leaf": ["OAK", "MAPLE", "BIRCH", "WILLOW", "PINE"],
}

var graph: MTreeGraph
var instance: MTreeGraphInstance

var _edit: GraphEdit
var _info: Label  # lives inside the Tree Mesher node
var _add_types: Array = []
var _tree_menu: MenuButton
var _confirm: ConfirmationDialog
var _confirm_action: Callable
var _name_dialog: ConfirmationDialog
var _name_edit: LineEdit
var _save_context: Dictionary = {}
var _save_timer: Timer


func _init() -> void:
	name = "MTree"
	custom_minimum_size = Vector2(280, 0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var bar := HFlowContainer.new()
	add_child(bar)

	var add := MenuButton.new()
	add.text = "Add"
	add.flat = false
	var popup := add.get_popup()
	for cat in CATEGORY_ORDER:
		popup.add_separator(cat)
		for type in MTreeSchema.NODES:
			if MTreeSchema.NODES[type]["category"] == cat:
				_add_types.append(type)
				popup.add_item(MTreeSchema.NODES[type]["title"], _add_types.size() - 1)
	popup.id_pressed.connect(_on_add_node)
	bar.add_child(add)

	_tree_menu = MenuButton.new()
	_tree_menu.text = "Tree"
	_tree_menu.flat = false
	_tree_menu.about_to_popup.connect(_fill_tree_menu)
	_tree_menu.get_popup().index_pressed.connect(_on_tree_menu)
	bar.add_child(_tree_menu)

	var del := Button.new()
	del.text = "Delete"
	del.tooltip_text = "Delete the selected node(s)"
	del.pressed.connect(_on_delete_pressed)
	bar.add_child(del)

	var focus := Button.new()
	focus.text = "Focus"
	focus.tooltip_text = "Show only the 3D view and this dock"
	focus.toggle_mode = true
	focus.toggled.connect(func(on: bool): focus_toggled.emit(on))
	bar.add_child(focus)

	_edit = GraphEdit.new()
	_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_edit.right_disconnects = true
	_edit.minimap_enabled = false
	_edit.snapping_enabled = false
	_edit.show_grid = false
	_edit.connection_request.connect(_on_connection_request)
	_edit.disconnection_request.connect(_on_disconnection_request)
	_edit.delete_nodes_request.connect(_on_delete_request)
	_edit.end_node_move.connect(_on_graph_changed)
	add_child(_edit)

	_confirm = ConfirmationDialog.new()
	_confirm.confirmed.connect(_on_confirmed)
	add_child(_confirm)

	_name_dialog = ConfirmationDialog.new()
	_name_dialog.title = "Preset"
	_name_dialog.ok_button_text = "Save"
	_name_dialog.add_button("Delete", false, "delete")
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "Preset name"
	_name_edit.custom_minimum_size.x = 260
	_name_dialog.add_child(_name_edit)
	_name_dialog.register_text_enter(_name_edit)
	_name_dialog.confirmed.connect(_on_preset_save)
	_name_dialog.custom_action.connect(_on_preset_delete)
	add_child(_name_dialog)

	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 1.0
	_save_timer.timeout.connect(_save_graph)
	add_child(_save_timer)


# ------------------------------------------------------------------ target
func set_target(g: MTreeGraph, inst: MTreeGraphInstance = null) -> void:
	if graph != null and graph.changed.is_connected(_on_graph_changed):
		graph.changed.disconnect(_on_graph_changed)
	if instance != null and is_instance_valid(instance) and instance.generated.is_connected(_on_generated):
		instance.generated.disconnect(_on_generated)
	graph = g
	instance = inst
	if graph != null:
		graph.changed.connect(_on_graph_changed)
	if instance != null:
		instance.generated.connect(_on_generated)
	_rebuild()


func _has_instance() -> bool:
	return instance != null and is_instance_valid(instance)


func _on_generated(ok: bool, message: String) -> void:
	_set_status(message, not ok)


func _on_graph_changed() -> void:
	_save_timer.start()  # save 1 s after the last change (generation itself is immediate)


func _save_graph() -> void:
	if graph == null:
		return
	var path := graph.resource_path
	if path != "" and not "::" in path:
		ResourceSaver.save(graph, path)
	else:
		EditorInterface.mark_scene_as_unsaved()


func _set_status(text: String, is_error: bool = false) -> void:
	if _info == null or not is_instance_valid(_info):
		return
	_info.text = text
	_info.add_theme_color_override("font_color", Color(1, 0.45, 0.4) if is_error else Color(0.7, 0.9, 0.7))


func _ask(text: String, action: Callable) -> void:
	_confirm_action = action
	_confirm.dialog_text = text
	_confirm.popup_centered()


func _on_confirmed() -> void:
	if _confirm_action.is_valid():
		_confirm_action.call()


# ------------------------------------------------------------------ add / delete
func _on_add_node(idx: int) -> void:
	if graph == null:
		return
	var center := (_edit.scroll_offset + _edit.size * 0.5) / _edit.zoom
	graph.add_node(_add_types[idx], center)
	_rebuild()


func _on_delete_pressed() -> void:
	var names: Array = []
	for gn in _edit.get_children():
		if gn is GraphNode and gn.selected:
			names.append(gn.name)
	_on_delete_request(names)


func _on_delete_request(names: Array) -> void:
	var ids: Array = []
	for n in names:
		var gn := _edit.get_node_or_null(NodePath(n)) as GraphNode
		if gn != null and graph.get_node_data(gn.get_meta("mt_id")).get("type", "Mesher") != "Mesher":
			ids.append(gn.get_meta("mt_id"))
	if ids.is_empty():
		_set_status("Select a node first (tap its title). The Tree Mesher cannot be deleted.", true)
		return
	_ask("Delete %d node(s)?" % ids.size(), _delete_nodes.bind(ids))


func _delete_nodes(ids: Array) -> void:
	for id in ids:
		graph.remove_node(id)
	_rebuild()


# ------------------------------------------------------------------ tree presets
func _fill_tree_menu() -> void:
	var p := _tree_menu.get_popup()
	p.clear()
	p.add_separator("Built-in")
	_menu_item(p, "Default", ["builtin", ""])
	for t in MTreeSchema.PRESETS["TreeTemplates"]:
		_menu_item(p, t["label"], ["builtin", t["id"]])
	p.add_separator("My trees")
	for preset in MTreePresets.tree_names():
		_menu_item(p, preset, ["custom", preset])
	p.add_separator()
	_menu_item(p, "Save tree as preset...", ["save", ""])


func _menu_item(p: PopupMenu, label: String, data: Array) -> void:
	p.add_item(label)
	p.set_item_metadata(p.item_count - 1, data)


func _on_tree_menu(index: int) -> void:
	if graph == null:
		return
	var data: Array = _tree_menu.get_popup().get_item_metadata(index)
	if data[0] == "save":
		_open_name_dialog({"kind": "tree"})
	else:
		_ask("Replace the current tree?", _load_tree.bind(data[0], data[1]))


func _load_tree(source: String, key: String) -> void:
	var nodes: Array
	var connections: Array
	var next_id: int
	if source == "builtin":
		var fresh := MTreeGraph.create_from_template(key)
		nodes = fresh.nodes
		connections = fresh.connections
		next_id = fresh.next_id
	else:
		var data := MTreePresets.tree_preset(key)
		if data.is_empty():
			return
		nodes = data["nodes"].duplicate(true)
		connections = data["connections"].duplicate(true)
		next_id = data["next_id"]
	graph.nodes = nodes
	graph.connections = connections
	graph.next_id = next_id
	graph.emit_changed()
	_rebuild()


# ------------------------------------------------------------------ node presets
func _make_preset_row(id: int, type: String) -> Control:
	var ob := OptionButton.new()
	ob.add_item("Preset...")
	for key in BUILTIN_PRESETS.get(type, []):
		ob.add_item(String(key).capitalize())
		ob.set_item_metadata(ob.item_count - 1, ["builtin", key])
	for preset in MTreePresets.node_names(type):
		ob.add_item("* " + preset)
		ob.set_item_metadata(ob.item_count - 1, ["custom", preset])
	ob.add_item("Save as preset...")
	ob.set_item_metadata(ob.item_count - 1, ["save", ""])
	ob.item_selected.connect(_on_preset_selected.bind(id, type, ob))
	return ob


func _on_preset_selected(index: int, id: int, type: String, ob: OptionButton) -> void:
	if index <= 0:
		return
	var data: Array = ob.get_item_metadata(index)
	if data[0] == "save":
		ob.select(0)
		_open_name_dialog({"kind": "node", "id": id, "type": type})
		return
	var P: Dictionary = MTreeSchema.PRESETS
	var key: String = data[1]
	var values: Dictionary = {}
	if data[0] == "custom":
		values = MTreePresets.node_preset(type, key)
	elif type == "Trunk":
		values = MTreeGraph.merge(P["DefaultTrunk"], P["Trunk"].get(key, {}))
	elif type == "Branch" and key == "RANDOM":
		values = {
			"length": randi_range(5, 15), "branches_density": 0.4 + randi_range(0, 8) / 10.0,
			"start_angle": randi_range(30, 80), "gravity_strength": randi_range(5, 20),
			"up_attraction": 0.1 + randi_range(0, 5) / 10.0, "flatness": randi_range(1, 5) / 10.0,
			"stiffness": 0.05 + randi_range(0, 3) / 10.0,
		}
	elif type == "Leaf":
		values = P["Leaf"][key]["params"]
	else:
		values = P[type].get(key, {})
	graph.apply_params(id, values)
	_rebuild.call_deferred()  # rebuilding frees this OptionButton


func _open_name_dialog(context: Dictionary) -> void:
	_save_context = context
	_name_edit.text = ""
	_name_dialog.popup_centered()
	_name_edit.grab_focus()


func _on_preset_save() -> void:
	var preset := _name_edit.text.strip_edges()
	if preset == "":
		return
	var err: Error
	if _save_context["kind"] == "tree":
		err = MTreePresets.save_tree(preset, graph)
	else:
		err = MTreePresets.save_node(_save_context["type"], preset, graph.get_node_data(_save_context["id"])["params"])
	_rebuild()
	_set_status(("Preset '%s' saved" % preset) if err == OK else ("Saving preset failed (%d)" % err), err != OK)


func _on_preset_delete(action: StringName) -> void:
	var preset := _name_edit.text.strip_edges()
	if action != &"delete" or preset == "":
		return
	if _save_context["kind"] == "tree":
		MTreePresets.delete_tree(preset)
	else:
		MTreePresets.delete_node(_save_context["type"], preset)
	_name_dialog.hide()
	_rebuild()
	_set_status("Preset '%s' deleted" % preset)


# ------------------------------------------------------------------ bake / export
func _ask_path(extensions: String, description: String, default_name: String, access: int, action: Callable) -> void:
	if not _has_instance():
		return
	var dlg := EditorFileDialog.new()
	dlg.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	dlg.access = access
	dlg.add_filter(extensions, description)
	dlg.current_file = default_name
	dlg.file_selected.connect(_on_path_chosen.bind(dlg, action))
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered_ratio(0.8)


func _on_path_chosen(path: String, dlg: Node, action: Callable) -> void:
	_set_status(action.call(path))
	dlg.queue_free()


func _on_bake() -> void:
	_ask_path("*.res, *.tres", "Godot mesh", "tree.res", EditorFileDialog.ACCESS_RESOURCES, instance.bake_to)


func _on_export() -> void:
	_ask_path("*.glb, *.gltf", "glTF", "tree.glb", EditorFileDialog.ACCESS_FILESYSTEM, instance.export_gltf)


# ------------------------------------------------------------------ Tree Mesher controls
func _add_mesher_controls(gn: GraphNode) -> void:
	gn.add_child(HSeparator.new())
	if not _has_instance():
		var hint := Label.new()
		hint.text = "Select an MTreeGraphInstance to generate."
		gn.add_child(hint)
	else:
		_toggle(gn, "Auto generate", "auto_generate")
		_toggle(gn, "Live preview (low quality while dragging)", "live_preview")
		_toggle(gn, "Threading", "threaded")
		_button(gn, "Generate tree", instance.request_generate)
		var row := HBoxContainer.new()
		gn.add_child(row)
		_button(row, "Save .res", _on_bake)
		_button(row, "Export glTF/GLB", _on_export)
	_info = Label.new()
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info.custom_minimum_size.x = 240
	gn.add_child(_info)


func _toggle(parent: Control, label: String, property: String) -> void:
	var cb := CheckBox.new()
	cb.text = label
	cb.button_pressed = bool(instance.get(property))
	cb.toggled.connect(_on_toggle.bind(property))
	parent.add_child(cb)


func _on_toggle(on: bool, property: String) -> void:
	if not _has_instance():
		return
	instance.set(property, on)
	EditorInterface.mark_scene_as_unsaved()
	if property == "auto_generate" and on:
		instance.request_generate()


func _button(parent: Control, label: String, action: Callable) -> void:
	var b := Button.new()
	b.text = label
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(action)
	parent.add_child(b)


func _set_interactive(on: bool) -> void:
	if _has_instance():
		instance.set_interactive(on)


# ------------------------------------------------------------------ graph <-> GraphEdit
func _rebuild() -> void:
	_edit.clear_connections()
	for c in _edit.get_children():
		if c is GraphNode:
			_edit.remove_child(c)
			c.queue_free()
	_info = null
	if graph == null:
		return
	for nd in graph.nodes:
		_edit.add_child(_create_graph_node(nd))
	_rebuild_connections()
	var err := graph.validate()
	if err != "":
		_set_status(err, true)
	elif _has_instance():
		_set_status(instance.last_message, not instance.last_ok)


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
			var editors: Dictionary = gn.get_meta("editors")
			for pname in editors:
				(editors[pname] as Control).visible = graph.property_source(gn.get_meta("mt_id"), pname) == -1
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
	var editors: Dictionary = {}

	var tree_in: bool = def.get("tree_in", false)
	var tree_out: bool = def.get("tree_out", false)
	var prop_out: bool = def.get("prop_out", false)
	if tree_in or tree_out or prop_out:
		var head := Label.new()
		head.text = "Tree" if (tree_in or tree_out) else "value"
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if tree_in else HORIZONTAL_ALIGNMENT_RIGHT
		gn.add_child(head)
		gn.set_slot(gn.get_child_count() - 1, tree_in, TREE_SLOT, TREE_COLOR, tree_out or prop_out,
			PROP_SLOT if prop_out else TREE_SLOT, PROP_COLOR if prop_out else TREE_COLOR)
		if tree_in:
			in_ports.append("")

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
		gn.add_child(_make_param_row(id, p, editors))
		if p["kind"] == "property":
			gn.set_slot(gn.get_child_count() - 1, true, PROP_SLOT, PROP_COLOR, false, 0, Color.WHITE)
			in_ports.append(p["name"])

	if type == "Mesher":
		_add_mesher_controls(gn)

	gn.set_meta("in_ports", in_ports)
	gn.set_meta("editors", editors)
	return gn


func _make_param_row(id: int, p: Dictionary, editors: Dictionary) -> Control:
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
			var nf := MTreeNumberField.new()
			nf.setup(float(current),
				float(p["min"]) if p["min"] != null else -INF,
				float(p["max"]) if p["max"] != null else INF,
				_drag_step_for(p), kind == "int")
			nf.tooltip_text = p["desc"]
			nf.value_changed.connect(func(v: float): graph.set_param(id, pname, v))
			nf.drag_started.connect(_set_interactive.bind(true))
			nf.drag_ended.connect(_set_interactive.bind(false))
			editor = nf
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


func _on_dice(field: MTreeNumberField) -> void:
	field.set_value(randi_range(0, 10000), true)


## How much a value changes per 8 px of drag: ~1/100 of its range, rounded to 1/2/5 x 10^n.
func _drag_step_for(p: Dictionary) -> float:
	if p["kind"] == "int":
		return 1.0
	var span: float
	if p["min"] != null and p["max"] != null:
		span = float(p["max"]) - float(p["min"])
	else:
		span = maxf(absf(float(p["default"])) * 4.0, 1.0)
	var x := maxf(span / 100.0, 0.0001)
	var e := pow(10.0, floorf(log(x) / log(10.0)))
	var m := x / e
	var n := 1.0 if m < 1.5 else (2.0 if m < 3.5 else (5.0 if m < 7.5 else 10.0))
	return n * e


# ------------------------------------------------------------------ GraphEdit signals
func _on_connection_request(from_node: StringName, _from_port: int, to_node: StringName, to_port: int) -> void:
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


func _on_disconnection_request(from_node: StringName, _from_port: int, to_node: StringName, to_port: int) -> void:
	var a := _edit.get_node_or_null(NodePath(from_node)) as GraphNode
	var b := _edit.get_node_or_null(NodePath(to_node)) as GraphNode
	if a == null or b == null:
		return
	var to_param: String = (b.get_meta("in_ports") as Array)[to_port]
	graph.disconnect_nodes(a.get_meta("mt_id"), b.get_meta("mt_id"), to_param)
	_rebuild_connections()
