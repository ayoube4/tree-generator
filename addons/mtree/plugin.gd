@tool
extends EditorPlugin
## MTree graph editor as a dock on the right (next to Inspector / Scene). Needs Godot 4.6+ (EditorDock).
## The "Focus" button (logic adapted from the dock plugin you sent) hides everything except the 3D view and this dock.
## All generation controls live in the Tree Mesher node of the graph.

var dock: EditorDock
var _panel: MTreeEditorPanel


func _enter_tree() -> void:
	_panel = MTreeEditorPanel.new()
	_panel.focus_toggled.connect(_set_focus_mode)
	dock = EditorDock.new()
	dock.title = "MTree"
	dock.default_slot = EditorDock.DOCK_SLOT_RIGHT_UL
	dock.available_layouts = EditorDock.DOCK_LAYOUT_VERTICAL | EditorDock.DOCK_LAYOUT_HORIZONTAL
	dock.add_child(_panel)
	add_dock(dock)


func _exit_tree() -> void:
	_set_focus_mode(false)  # never leave the editor UI hidden
	if dock:
		remove_dock(dock)
		dock.queue_free()
		dock = null


func _handles(object: Object) -> bool:
	return object is MTreeGraphInstance or object is MTreeGraph


func _edit(object: Object) -> void:
	if object == null or _panel == null:
		return
	if object is MTreeGraphInstance:
		var inst := object as MTreeGraphInstance
		if inst.graph == null:
			inst.graph = MTreeGraph.create_default()
		_panel.set_target(inst.graph, inst)
	elif object is MTreeGraph:
		_panel.set_target(object as MTreeGraph, null)


# ---------- Focus mode (only 3D view + MTree dock) ----------
var _focus_on := false
var _hidden := {}  # [control, property] -> old value


func _set_focus_mode(on: bool) -> void:
	_focus_on = on
	if on:
		EditorInterface.set_main_screen_editor("3D")
		dock.make_visible()
		_apply_focus()
		return
	for key in _hidden:
		if is_instance_valid(key[0]):
			key[0].set(key[1], _hidden[key])
	_hidden.clear()


func _process(_delta: float) -> void:
	if _focus_on:  # the editor re-shows some bars on resize (e.g. virtual keyboard)
		_apply_focus()


func _apply_focus() -> void:
	var base := EditorInterface.get_base_control()
	var view: Node = EditorInterface.get_editor_viewport_3d(0).get_parent()
	while view != base and view.get_class() != "Node3DEditorViewport":
		view = view.get_parent()
	if view == base or dock == null or not base.is_ancestor_of(dock):
		return  # unknown layout or floating dock: hide nothing

	var targets: Array[Node] = [view, dock]
	var path := {}
	for target in targets:
		var node: Node = target.get_parent()
		while node != base:
			path[node] = true
			node = node.get_parent()
	_hide_others(base, targets, path)


func _hide_others(node: Node, targets: Array[Node], path: Dictionary) -> void:
	if node is TabContainer:
		_change(node, "tabs_visible", false)
	for child in node.get_children():
		if child in targets:
			continue
		if path.has(child):
			_hide_others(child, targets, path)
		elif child is Control and child.visible:
			_change(child, "visible", false)


func _change(control: Object, property: String, value: Variant) -> void:
	if control.get(property) == value:
		return
	var key := [control, property]
	if not _hidden.has(key):
		_hidden[key] = control.get(property)
	control.set(property, value)
