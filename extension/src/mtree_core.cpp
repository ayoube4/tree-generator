#include "mtree_core.h"

#include <string>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include "mtree_bridge.hpp"

using namespace godot;

// NOTE: this file is compiled with exceptions disabled (godot-cpp default). It never throws and never
// catches: the bridge (compiled with exceptions) converts every error into Result::error.
namespace
{
std::string to_std(const String &s) { return std::string(s.utf8().get_data()); }

bool parse_value(const Variant &v, mtree_bridge::Value &out, String &err)
{
	switch (v.get_type())
	{
		case Variant::BOOL:
			out.num = ((bool)v) ? 1.0 : 0.0;
			return true;
		case Variant::INT:
			out.num = (double)(int64_t)v;
			return true;
		case Variant::FLOAT:
			out.num = (double)v;
			return true;
		case Variant::DICTIONARY:
		{
			Dictionary d = v;
			out.kind = mtree_bridge::Value::Prop;
			out.prop_kind = to_std(String(d.get("kind", "")));
			Array keys = d.keys();
			for (int i = 0; i < keys.size(); i++)
			{
				String k = keys[i];
				if (k == "kind") continue;
				Variant x = d[keys[i]];
				if (x.get_type() != Variant::FLOAT && x.get_type() != Variant::INT)
				{
					err = "property field '" + k + "' must be a number";
					return false;
				}
				out.prop[to_std(k)] = (double)x;
			}
			return true;
		}
		default:
			err = "unsupported value type";
			return false;
	}
}

bool parse_params(const Dictionary &d, mtree_bridge::Params &out, String &err)
{
	Array keys = d.keys();
	for (int i = 0; i < keys.size(); i++)
	{
		String k = keys[i];
		mtree_bridge::Value val;
		String e;
		if (!parse_value(d[keys[i]], val, e))
		{
			err = "'" + k + "': " + e;
			return false;
		}
		out[to_std(k)] = val;
	}
	return true;
}

bool parse_spec(const Dictionary &d, mtree_bridge::FuncSpec &out, String &err, int depth = 0)
{
	if (depth > 256)
	{
		err = "function chain too deep";
		return false;
	}
	out.type = to_std(String(d.get("type", "")));
	if (!parse_params(Dictionary(d.get("params", Dictionary())), out.params, err)) return false;
	Array children = d.get("children", Array());
	for (int i = 0; i < children.size(); i++)
	{
		mtree_bridge::FuncSpec c;
		if (!parse_spec(Dictionary(children[i]), c, err, depth + 1)) return false;
		out.children.push_back(std::move(c));
	}
	return true;
}

template <typename PackedT>
Variant pack_float(const std::vector<float> &v)
{
	PackedT a;
	a.resize((int64_t)v.size());
	for (size_t i = 0; i < v.size(); i++) a.set((int64_t)i, v[i]);
	return a;
}

Dictionary to_dictionary(const mtree_bridge::Result &r)
{
	Dictionary out;
	out["ok"] = r.ok;
	out["error"] = String::utf8(r.error.c_str());
	if (!r.ok) return out;
	const auto &m = r.mesh;

	PackedVector3Array vertices, normals;
	PackedVector2Array uvs;
	PackedInt32Array indices;
	const int64_t n = (int64_t)(m.positions.size() / 3);
	vertices.resize(n);
	normals.resize(n);
	uvs.resize(n);
	for (int64_t i = 0; i < n; i++)
	{
		vertices.set(i, Vector3(m.positions[i * 3], m.positions[i * 3 + 1], m.positions[i * 3 + 2]));
		normals.set(i, Vector3(m.normals[i * 3], m.normals[i * 3 + 1], m.normals[i * 3 + 2]));
		uvs.set(i, Vector2(m.uvs[i * 2], m.uvs[i * 2 + 1]));
	}
	indices.resize((int64_t)m.indices.size());
	for (size_t i = 0; i < m.indices.size(); i++) indices.set((int64_t)i, m.indices[i]);

	out["vertices"] = vertices;
	out["normals"] = normals;
	out["uvs"] = uvs;
	out["indices"] = indices;
	if (!m.custom0.empty())
	{
		out["custom0"] = pack_float<PackedFloat32Array>(m.custom0);
		out["custom1"] = pack_float<PackedFloat32Array>(m.custom1);
		out["custom2"] = pack_float<PackedFloat32Array>(m.custom2);
	}
	return out;
}

Dictionary fail(const String &msg)
{
	Dictionary d;
	d["ok"] = false;
	d["error"] = msg;
	return d;
}
} // namespace

void MTreeCore::_bind_methods()
{
	ClassDB::bind_method(D_METHOD("generate_tree", "spec", "mesher"), &MTreeCore::generate_tree);
	ClassDB::bind_method(D_METHOD("generate_leaf", "params"), &MTreeCore::generate_leaf);
	ClassDB::bind_method(D_METHOD("get_core_version"), &MTreeCore::get_core_version);
}

Dictionary MTreeCore::generate_tree(const Dictionary &p_spec, const Dictionary &p_mesher) const
{
	mtree_bridge::FuncSpec spec;
	String err;
	if (!parse_spec(p_spec, spec, err)) return fail("Invalid spec: " + err);
	mtree_bridge::MesherSpec ms;
	ms.radial_resolution = (int)(int64_t)p_mesher.get("radial_resolution", 32);
	ms.smooth_iterations = (int)(int64_t)p_mesher.get("smooth_iterations", 4);
	ms.attributes = (bool)p_mesher.get("attributes", true);
	return to_dictionary(mtree_bridge::generate_tree(spec, ms));
}

Dictionary MTreeCore::generate_leaf(const Dictionary &p_params) const
{
	mtree_bridge::Params params;
	String err;
	if (!parse_params(p_params, params, err)) return fail("Invalid params: " + err);
	return to_dictionary(mtree_bridge::generate_leaf(params));
}

String MTreeCore::get_core_version() const { return String::utf8(mtree_bridge::core_version().c_str()); }
