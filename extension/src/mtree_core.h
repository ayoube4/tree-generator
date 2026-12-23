#pragma once
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>

namespace godot
{
// Thin GDExtension class. All logic lives in mtree_bridge (godot-free) + the untouched MTree core.
//
//   generate_tree(spec, mesher) -> Dictionary
//     spec   = { "type": "Trunk", "params": {name: float | bool | {"kind": "random"|"ramp"|"constant", ...}},
//                "children": [spec, ...] }
//     mesher = { "radial_resolution": int, "smooth_iterations": int, "attributes": bool }
//   generate_leaf(params) -> Dictionary
//   result = { "ok": bool, "error": String, "vertices": PackedVector3Array, "normals": PackedVector3Array,
//              "uvs": PackedVector2Array, "indices": PackedInt32Array,
//              "custom0"/"custom1"/"custom2": PackedFloat32Array (RGBA float per vertex, optional) }
class MTreeCore : public RefCounted
{
	GDCLASS(MTreeCore, RefCounted)

  protected:
	static void _bind_methods();

  public:
	Dictionary generate_tree(const Dictionary &p_spec, const Dictionary &p_mesher) const;
	Dictionary generate_leaf(const Dictionary &p_params) const;
	String get_core_version() const;
};
} // namespace godot
