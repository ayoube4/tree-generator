@tool
extends EditorPlugin

var _panel: MTreeEditorPanel


func _enter_tree() -> void:
	_panel = MTreeEditorPanel.new()
	add_control_to_bottom_panel(_panel, "MTree")


func _exit_tree() -> void:
	if _panel != null:
		remove_control_from_bottom_panel(_panel)
		_panel.queue_free()
		_panel = null


func _handles(object: Object) -> bool:
	return object is MTreeInstance or object is MTreeGraph


func _edit(object: Object) -> void:
	if object == null:
		return
	if object is MTreeInstance:
		var inst := object as MTreeInstance
		if inst.graph == null:
			inst.graph = MTreeGraph.create_default()
		_panel.set_target(inst.graph, inst)
	elif object is MTreeGraph:
		_panel.set_target(object as MTreeGraph, null)


func _make_visible(visible: bool) -> void:
	if visible:
		make_bottom_panel_item_visible(_panel)
