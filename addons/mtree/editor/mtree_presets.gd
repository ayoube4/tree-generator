@tool
class_name MTreePresets
extends RefCounted
## Custom presets (per node type, and whole trees). One file in the editor's data folder, so every project
## opened by this Godot editor shares them. Clearing the editor app's data removes them.


static func path() -> String:
	return EditorInterface.get_editor_paths().get_data_dir().path_join("mtree_presets.cfg")


static func _load() -> Dictionary:
	var cfg := ConfigFile.new()
	var d: Dictionary = {}
	if cfg.load(path()) == OK:
		d = cfg.get_value("presets", "data", {})
	if not d.has("node"):
		d["node"] = {}
	if not d.has("tree"):
		d["tree"] = {}
	return d


static func _store(d: Dictionary) -> Error:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(path()) and cfg.load(path()) != OK:
		return ERR_FILE_CORRUPT  # never overwrite a file we could not read
	cfg.set_value("presets", "data", d)
	return cfg.save(path())


static func node_names(type: String) -> Array:
	var names: Array = (_load()["node"].get(type, {}) as Dictionary).keys()
	names.sort()
	return names


static func node_preset(type: String, preset: String) -> Dictionary:
	return (_load()["node"].get(type, {}) as Dictionary).get(preset, {})


static func save_node(type: String, preset: String, params: Dictionary) -> Error:
	var d := _load()
	if not d["node"].has(type):
		d["node"][type] = {}
	d["node"][type][preset] = params.duplicate(true)
	return _store(d)


static func delete_node(type: String, preset: String) -> Error:
	var d := _load()
	if d["node"].has(type):
		d["node"][type].erase(preset)
	return _store(d)


static func tree_names() -> Array:
	var names: Array = (_load()["tree"] as Dictionary).keys()
	names.sort()
	return names


static func tree_preset(preset: String) -> Dictionary:
	return _load()["tree"].get(preset, {})


static func save_tree(preset: String, graph: MTreeGraph) -> Error:
	var d := _load()
	d["tree"][preset] = {"nodes": graph.nodes.duplicate(true), "connections": graph.connections.duplicate(true), "next_id": graph.next_id}
	return _store(d)


static func delete_tree(preset: String) -> Error:
	var d := _load()
	d["tree"].erase(preset)
	return _store(d)
