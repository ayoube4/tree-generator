#include "mtree_bridge.hpp"

#include <cmath>
#include <cstdint>
#include <memory>
#include <stdexcept>
#include <unordered_map>

#include "source/leaf/LeafShapeGenerator.hpp"
#include "source/meshers/manifold_mesher/ManifoldMesher.hpp"
#include "source/tree/Tree.hpp"
#include "source/tree_functions/BranchFunction.hpp"
#include "source/tree_functions/GrowthFunction.hpp"
#include "source/tree_functions/PipeRadiusFunction.hpp"
#include "source/tree_functions/TrunkFunction.hpp"
#include "source/tree_functions/base_types/Property.hpp"

using namespace Mtree;

namespace mtree_bridge
{
namespace
{
// ---------- value helpers ----------
float num(const Value& v, const std::string& name)
{
	if (v.kind != Value::Num)
		throw std::invalid_argument("parameter '" + name + "' does not accept a Property node");
	return (float)v.num;
}

PropertyWrapper to_property(const Value& v)
{
	PropertyWrapper w;
	if (v.kind == Value::Num)
	{
		ConstantProperty c((float)v.num);
		w.set_property(c);
		return w;
	}
	auto get = [&](const char* k, float def) {
		auto it = v.prop.find(k);
		return it == v.prop.end() ? def : (float)it->second;
	};
	if (v.prop_kind == "random")
	{
		RandomProperty p; // same defaults as the python binding (py::init<>)
		p.min_value = get("min", p.min_value);
		p.max_value = get("max", p.max_value);
		w.set_property(p);
	}
	else if (v.prop_kind == "ramp")
	{
		SimpleCurveProperty p;
		p.x_min = get("x_min", p.x_min);
		p.x_max = get("x_max", p.x_max);
		p.y_min = get("y_min", p.y_min);
		p.y_max = get("y_max", p.y_max);
		p.power = get("power", p.power);
		w.set_property(p);
	}
	else if (v.prop_kind == "constant")
	{
		ConstantProperty p(get("value", 1.f));
		w.set_property(p);
	}
	else
		throw std::invalid_argument("unknown property kind '" + v.prop_kind + "'");
	return w;
}

[[noreturn]] void unknown(const std::string& type, const std::string& name)
{
	throw std::invalid_argument("unknown parameter '" + name + "' for " + type);
}

// ---------- function builders (mirror python construct_function / pybind def_readwrite) ----------
void apply_trunk(TrunkFunction& f, const Params& p)
{
	for (auto& [k, v] : p)
	{
		if (k == "seed") f.seed = (int)num(v, k);
		else if (k == "length") f.length = num(v, k);
		else if (k == "start_radius") f.start_radius = num(v, k);
		else if (k == "end_radius") f.end_radius = num(v, k);
		else if (k == "shape") f.shape = num(v, k);
		else if (k == "up_attraction") f.up_attraction = num(v, k);
		else if (k == "resolution") f.resolution = num(v, k);
		else if (k == "randomness") f.randomness = num(v, k);
		else unknown("Trunk", k);
	}
}

void apply_pipe(PipeRadiusFunction& f, const Params& p)
{
	for (auto& [k, v] : p)
	{
		if (k == "seed") f.seed = (int)num(v, k);
		else if (k == "end_radius") f.end_radius = num(v, k);
		else if (k == "constant_growth") f.constant_growth = num(v, k);
		else if (k == "power") f.power = num(v, k);
		else unknown("PipeRadius", k);
	}
}

void apply_branch(BranchFunction& f, const Params& p)
{
	for (auto& [k, v] : p)
	{
		// PropertyWrapper parameters (accept Property nodes)
		if (k == "length") f.length = to_property(v);
		else if (k == "start_radius") f.start_radius = to_property(v);
		else if (k == "randomness") f.randomness = to_property(v);
		else if (k == "start_angle") f.start_angle = to_property(v);
		// plain
		else if (k == "seed") f.seed = (int)num(v, k);
		else if (k == "end_radius") f.end_radius = num(v, k);
		else if (k == "break_chance") f.break_chance = num(v, k);
		else if (k == "resolution") f.resolution = num(v, k);
		else if (k == "flatness") f.flatness = num(v, k);
		// distribution
		else if (k == "start") f.distribution->start = num(v, k);
		else if (k == "end") f.distribution->end = num(v, k);
		else if (k == "branches_density") f.distribution->density = num(v, k);
		else if (k == "phillotaxis") f.distribution->phillotaxis = num(v, k);
		// gravity
		else if (k == "gravity_strength") f.gravity->strength = num(v, k);
		else if (k == "stiffness") f.gravity->stiffness = num(v, k);
		else if (k == "up_attraction") f.gravity->up_attraction = num(v, k);
		// split
		else if (k == "split_proba") f.split->probability = num(v, k);
		else if (k == "split_radius") f.split->radius = num(v, k);
		else if (k == "split_angle") f.split->angle = num(v, k);
		// crown
		else if (k == "crown_shape") f.crown->shape = (CrownShape)(int)num(v, k);
		else if (k == "crown_base_size") f.crown->base_size = num(v, k);
		else if (k == "crown_height") f.crown->height = num(v, k);
		else if (k == "angle_variation") f.crown->angle_variation = num(v, k);
		else unknown("Branch", k);
	}
}

void apply_growth(GrowthFunction& f, const Params& p)
{
	for (auto& [k, v] : p)
	{
		float x = num(v, k);
		if (k == "seed") f.seed = (int)x;
		else if (k == "iterations") f.iterations = (int)x;
		else if (k == "preview_iteration") f.preview_iteration = (int)x;
		else if (k == "apical_dominance") f.apical_dominance = x;
		else if (k == "grow_threshold") f.grow_threshold = x;
		else if (k == "cut_threshold") f.cut_threshold = x;
		else if (k == "split_threshold") f.split_threshold = x;
		else if (k == "split_angle") f.split_angle = x;
		else if (k == "branch_length") f.branch_length = x;
		else if (k == "gravitropism") f.gravitropism = x;
		else if (k == "randomness") f.randomness = x;
		else if (k == "gravity_strength") f.gravity_strength = x;
		else if (k == "enable_lateral_branching") f.enable_lateral_branching = x != 0.f;
		else if (k == "lateral_start") f.lateral_start = x;
		else if (k == "lateral_end") f.lateral_end = x;
		else if (k == "lateral_density") f.lateral_density = x;
		else if (k == "lateral_activation") f.lateral_activation = x;
		else if (k == "lateral_angle") f.lateral_angle = x;
		else if (k == "enable_flowering") f.enable_flowering = x != 0.f;
		else if (k == "flower_threshold") f.flower_threshold = x;
		else unknown("Growth", k);
	}
}

std::shared_ptr<TreeFunction> build_function(const FuncSpec& s)
{
	std::shared_ptr<TreeFunction> fn;
	if (s.type == "Trunk")
	{
		auto f = std::make_shared<TrunkFunction>();
		apply_trunk(*f, s.params);
		fn = f;
	}
	else if (s.type == "Branch")
	{
		auto f = std::make_shared<BranchFunction>();
		apply_branch(*f, s.params);
		fn = f;
	}
	else if (s.type == "Growth")
	{
		auto f = std::make_shared<GrowthFunction>();
		apply_growth(*f, s.params);
		fn = f;
	}
	else if (s.type == "PipeRadius")
	{
		auto f = std::make_shared<PipeRadiusFunction>();
		apply_pipe(*f, s.params);
		fn = f;
	}
	else
		throw std::invalid_argument("unknown function type '" + s.type + "'");
	for (auto& c : s.children) // order preserved: it defines execution ids
		fn->add_child(build_function(c));
	return fn;
}

// ---------- Mesh -> Godot arrays ----------
// MTree is Z-up; Godot is Y-up. (x,y,z) -> (x,z,-y) is a proper rotation (keeps handedness).
inline Vector3 to_godot(const Vector3& v) { return Vector3(v.x(), v.z(), -v.y()); }

bool float_attr(const Mesh& m, const char* name, const std::vector<float>** out)
{
	auto it = m.attributes.find(name);
	if (it == m.attributes.end()) return false;
	auto* a = dynamic_cast<Attribute<float>*>(it->second.get());
	if (!a || a->data.size() != m.vertices.size()) return false;
	*out = &a->data;
	return true;
}
bool vec_attr(const Mesh& m, const char* name, const std::vector<Vector3>** out)
{
	auto it = m.attributes.find(name);
	if (it == m.attributes.end()) return false;
	auto* a = dynamic_cast<Attribute<Vector3>*>(it->second.get());
	if (!a || a->data.size() != m.vertices.size()) return false;
	*out = &a->data;
	return true;
}

MeshOut convert(const Mesh& m, bool attributes)
{
	MeshOut o;
	const size_t nv = m.vertices.size();
	std::vector<Vector3> gp(nv);
	for (size_t i = 0; i < nv; i++) gp[i] = to_godot(m.vertices[i]);

	// Expand (vertex, uv) pairs: Blender stores UVs per loop, Godot per vertex.
	std::unordered_map<uint64_t, int> remap;
	std::vector<int> src_vertex; // expanded vertex -> original vertex
	auto emit = [&](int v, int uv) -> int {
		uint64_t key = ((uint64_t)(uint32_t)v << 32) | (uint32_t)uv;
		auto it = remap.find(key);
		if (it != remap.end()) return it->second;
		int idx = (int)src_vertex.size();
		remap.emplace(key, idx);
		src_vertex.push_back(v);
		o.positions.insert(o.positions.end(), {gp[v].x(), gp[v].y(), gp[v].z()});
		float u = 0, w = 0;
		if (uv >= 0 && (size_t)uv < m.uvs.size()) { u = m.uvs[uv].x(); w = 1.f - m.uvs[uv].y(); }
		o.uvs.push_back(u);
		o.uvs.push_back(w);
		return idx;
	};

	std::vector<Vector3> acc(nv, Vector3::Zero());
	const bool has_uv_loops = m.uv_loops.size() == m.polygons.size();
	for (size_t p = 0; p < m.polygons.size(); p++)
	{
		const auto& q = m.polygons[p];
		const bool tri = (q[3] == q[2]) || (q[3] == q[0]) || q[3] < 0; // leaf triangles = degenerate quads
		const int ncorner = tri ? 3 : 4;
		int e[4];
		for (int c = 0; c < ncorner; c++)
			e[c] = emit(q[c], has_uv_loops ? m.uv_loops[p][c] : -1);
		auto add_tri = [&](int a, int b, int c) {
			o.indices.push_back(e[a]); o.indices.push_back(e[b]); o.indices.push_back(e[c]);
			// original winding is clockwise-outward (Blender side flips it), so outward = -cross
			Vector3 n = -(gp[q[b]] - gp[q[a]]).cross(gp[q[c]] - gp[q[a]]);
			acc[q[a]] += n; acc[q[b]] += n; acc[q[c]] += n;
		};
		add_tri(0, 1, 2);
		if (!tri) add_tri(0, 2, 3);
	}
	o.normals.resize(src_vertex.size() * 3);
	for (size_t i = 0; i < src_vertex.size(); i++)
	{
		Vector3 n = acc[src_vertex[i]];
		float l = n.norm();
		n = l > 1e-12f ? Vector3(n / l) : Vector3(0, 1, 0);
		o.normals[i * 3] = n.x(); o.normals[i * 3 + 1] = n.y(); o.normals[i * 3 + 2] = n.z();
	}

	if (attributes)
	{
		const size_t n = src_vertex.size();
		o.custom0.assign(n * 4, 0.f); o.custom1.assign(n * 4, 0.f); o.custom2.assign(n * 4, 0.f);
		const std::vector<float>*radius = nullptr, *stem = nullptr, *depth = nullptr, *extent = nullptr,
		                        *phyllo = nullptr, *vein = nullptr;
		const std::vector<Vector3>*pivot = nullptr, *dir = nullptr;
		float_attr(m, "radius", &radius); float_attr(m, "stem_id", &stem);
		float_attr(m, "hierarchy_depth", &depth); float_attr(m, "branch_extent", &extent);
		float_attr(m, "phyllotaxis_angle", &phyllo); float_attr(m, "vein_distance", &vein);
		vec_attr(m, "pivot_position", &pivot); vec_attr(m, "direction", &dir);
		for (size_t i = 0; i < n; i++)
		{
			int v = src_vertex[i];
			if (radius) o.custom0[i * 4 + 0] = (*radius)[v];
			else if (vein) o.custom0[i * 4 + 0] = (*vein)[v];
			if (stem) o.custom0[i * 4 + 1] = (*stem)[v];
			if (depth) o.custom0[i * 4 + 2] = (*depth)[v];
			if (extent) o.custom0[i * 4 + 3] = (*extent)[v];
			if (pivot) { Vector3 g = to_godot((*pivot)[v]); o.custom1[i * 4] = g.x(); o.custom1[i * 4 + 1] = g.y(); o.custom1[i * 4 + 2] = g.z(); }
			if (phyllo) o.custom1[i * 4 + 3] = (*phyllo)[v];
			if (dir) { Vector3 g = to_godot((*dir)[v]); o.custom2[i * 4] = g.x(); o.custom2[i * 4 + 1] = g.y(); o.custom2[i * 4 + 2] = g.z(); }
		}
	}
	return o;
}
} // namespace

Result generate_tree(const FuncSpec& root, const MesherSpec& ms)
{
	Result r;
	try
	{
		Tree tree;
		tree.set_first_function(build_function(root));
		tree.execute_functions();
		ManifoldMesher mesher;
		mesher.radial_resolution = ms.radial_resolution;
		mesher.smooth_iterations = ms.smooth_iterations;
		Mesh mesh = mesher.mesh_tree(tree);
		r.mesh = convert(mesh, ms.attributes);
		r.ok = true;
	}
	catch (const std::exception& e) { r.error = e.what(); }
	catch (...) { r.error = "unknown error in MTree core"; }
	return r;
}

Result generate_leaf(const Params& p)
{
	Result r;
	try
	{
		LeafShapeGenerator g;
		for (auto& [k, v] : p)
		{
			float x = num(v, k);
			if (k == "m") g.m = x; else if (k == "a") g.a = x; else if (k == "b") g.b = x;
			else if (k == "n1") g.n1 = x; else if (k == "n2") g.n2 = x; else if (k == "n3") g.n3 = x;
			else if (k == "aspect_ratio") g.aspect_ratio = x;
			else if (k == "margin_type") g.margin_type = (MarginType)(int)x;
			else if (k == "tooth_count") g.tooth_count = (int)x;
			else if (k == "tooth_depth") g.tooth_depth = x;
			else if (k == "tooth_sharpness") g.tooth_sharpness = x;
			else if (k == "asymmetry_seed") g.asymmetry_seed = (int)x;
			else if (k == "enable_venation") g.enable_venation = x != 0.f;
			else if (k == "venation_type") g.venation_type = (VenationType)(int)x;
			else if (k == "vein_density") g.vein_density = x;
			else if (k == "kill_distance") g.kill_distance = x;
			else if (k == "attraction_distance") g.attraction_distance = x;
			else if (k == "growth_step_size") g.growth_step_size = x;
			else if (k == "midrib_curvature") g.midrib_curvature = x;
			else if (k == "cross_curvature") g.cross_curvature = x;
			else if (k == "vein_displacement") g.vein_displacement = x;
			else if (k == "edge_curl") g.edge_curl = x;
			else if (k == "contour_resolution") g.contour_resolution = (int)x;
			else if (k == "seed") g.seed = (int)x;
			else unknown("Leaf", k);
		}
		Mesh mesh = g.generate();
		r.mesh = convert(mesh, true);
		r.ok = true;
	}
	catch (const std::exception& e) { r.error = e.what(); }
	catch (...) { r.error = "unknown error in MTree core"; }
	return r;
}

std::string core_version() { return "mtree-core (as uploaded) + bridge 1"; }
} // namespace mtree_bridge
