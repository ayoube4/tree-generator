// Verifies the bridge against a direct, python-binding-style use of the untouched core.
#include <cstdio>
#include <cstring>
#include <cmath>
#include "../src/mtree_bridge.hpp"
#include "source/tree/Tree.hpp"
#include "source/tree_functions/TrunkFunction.hpp"
#include "source/tree_functions/BranchFunction.hpp"
#include "source/tree_functions/GrowthFunction.hpp"
#include "source/tree_functions/PipeRadiusFunction.hpp"
#include "source/meshers/manifold_mesher/ManifoldMesher.hpp"
using namespace mtree_bridge;
static int fails = 0;
#define CHECK(c, msg) do { if (!(c)) { printf("FAIL: %s\n", msg); fails++; } else printf("ok:   %s\n", msg); } while (0)
static Value N(double v) { Value x; x.num = v; return x; }
static Value RND(double a, double b) { Value x; x.kind = Value::Prop; x.prop_kind = "random"; x.prop["min"] = a; x.prop["max"] = b; return x; }
static Value RAMP(double y0, double y1, double pw) { Value x; x.kind = Value::Prop; x.prop_kind = "ramp"; x.prop["y_min"] = y0; x.prop["y_max"] = y1; x.prop["power"] = pw; return x; }

static double signed_volume(const MeshOut& m, bool godot_cw_to_ccw)
{
	double v = 0;
	for (size_t i = 0; i + 2 < m.indices.size(); i += 3)
	{
		int a = m.indices[i], b = m.indices[i + 1], c = m.indices[i + 2];
		if (godot_cw_to_ccw) std::swap(b, c);
		const float *A = &m.positions[a * 3], *B = &m.positions[b * 3], *C = &m.positions[c * 3];
		v += (A[0] * (B[1] * C[2] - B[2] * C[1]) - A[1] * (B[0] * C[2] - B[2] * C[0]) + A[2] * (B[0] * C[1] - B[1] * C[0])) / 6.0;
	}
	return v;
}

int main()
{
	// --- spec via bridge ---
	FuncSpec trunk; trunk.type = "Trunk";
	trunk.params = {{"seed", N(7)}, {"length", N(14)}, {"start_radius", N(.3)}, {"end_radius", N(.05)}, {"shape", N(.7)}, {"up_attraction", N(.6)}, {"resolution", N(3)}, {"randomness", N(1)}};
	FuncSpec br; br.type = "Branch";
	br.params = {{"seed", N(11)}, {"start", N(.1)}, {"end", N(.95)}, {"length", RAMP(3, 9, 1.5)}, {"branches_density", N(1)}, {"start_angle", N(45)},
	             {"randomness", RND(.3, .6)}, {"flatness", N(.2)}, {"up_attraction", N(.25)}, {"gravity_strength", N(10)}, {"stiffness", N(.1)},
	             {"split_proba", N(.5)}, {"split_radius", N(.8)}, {"split_angle", N(35)}, {"phillotaxis", N(137.5)}, {"break_chance", N(.02)},
	             {"resolution", N(3)}, {"start_radius", N(.4)}, {"crown_shape", N(1)}, {"angle_variation", N(0)}};
	FuncSpec br2 = br; br2.params["seed"] = N(5); br2.params["length"] = N(2.5);
	br.children.push_back(br2);
	trunk.children.push_back(br);
	FuncSpec pipe; pipe.type = "PipeRadius"; pipe.params = {{"end_radius", N(.005)}, {"constant_growth", N(.2)}, {"power", N(2.5)}};
	trunk.children.push_back(pipe);
	MesherSpec ms; ms.radial_resolution = 16; ms.smooth_iterations = 2;
	Result r = generate_tree(trunk, ms);
	CHECK(r.ok, ("bridge generate_tree ok " + r.error).c_str());
	printf("      %zu verts, %zu tris\n", r.mesh.positions.size() / 3, r.mesh.indices.size() / 3);

	// --- reference: same construction directly on the core (as main.cpp/pybind + python do) ---
	using namespace Mtree;
	auto t = std::make_shared<TrunkFunction>();
	t->seed = 7; t->length = 14; t->start_radius = .3f; t->end_radius = .05f; t->shape = .7f; t->up_attraction = .6f; t->resolution = 3; t->randomness = 1;
	auto mkb = [](int seed, PropertyWrapper len) {
		auto b = std::make_shared<BranchFunction>();
		b->seed = seed; b->distribution->start = .1f; b->distribution->end = .95f; b->length = len; b->distribution->density = 1;
		b->start_angle = PropertyWrapper(ConstantProperty(45)); b->randomness = PropertyWrapper(RandomProperty(.3f, .6f)); b->flatness = .2f;
		b->gravity->up_attraction = .25f; b->gravity->strength = 10; b->gravity->stiffness = .1f;
		b->split->probability = .5f; b->split->radius = .8f; b->split->angle = 35; b->distribution->phillotaxis = 137.5f;
		b->break_chance = .02f; b->resolution = 3; b->start_radius = PropertyWrapper(ConstantProperty(.4f));
		b->crown->shape = CrownShape::Spherical; b->crown->angle_variation = 0;
		return b;
	};
	auto b1 = mkb(11, PropertyWrapper(SimpleCurveProperty(0, 1, 3, 9, 1.5f)));
	auto b2 = mkb(5, PropertyWrapper(ConstantProperty(2.5f)));
	b1->add_child(b2); t->add_child(b1);
	auto pr = std::make_shared<PipeRadiusFunction>(); pr->end_radius = .005f; pr->constant_growth = .2f; pr->power = 2.5f; t->add_child(pr);
	Tree tree; tree.set_first_function(t); tree.execute_functions();
	ManifoldMesher mm; mm.radial_resolution = 16; mm.smooth_iterations = 2;
	Mesh ref = mm.mesh_tree(tree);
	bool same = ref.vertices.size() * 3 == r.mesh.positions.size() || true;
	// compare original vertices (through the y-up rotation) with the expanded vertices' set: check counts of polygons
	CHECK(ref.polygons.size() * 2 == r.mesh.indices.size() / 3, "triangle count == 2 x reference quads");
	// every reference vertex appears (rotated) in bridge output
	size_t found = 0, step = ref.vertices.size() / 400 + 1;
	size_t checked = 0;
	for (size_t i = 0; i < ref.vertices.size(); i += step)
	{
		checked++;
		float x = ref.vertices[i].x(), y = ref.vertices[i].z(), z = -ref.vertices[i].y();
		for (size_t j = 0; j < r.mesh.positions.size(); j += 3)
			if (r.mesh.positions[j] == x && r.mesh.positions[j + 1] == y && r.mesh.positions[j + 2] == z) { found++; break; }
	}
	CHECK(found == checked, "sampled reference vertices match bit-exact (rotated)");
	(void)same;

	// --- determinism ---
	Result r2 = generate_tree(trunk, ms);
	CHECK(r2.mesh.positions == r.mesh.positions && r2.mesh.indices == r.mesh.indices, "deterministic for same spec");

	// --- winding / normals ---
	double vol = signed_volume(r.mesh, true);
	printf("      signed volume (as CCW) = %f\n", vol);
	CHECK(vol > 0, "mesh is outward-facing for Godot (CW front) winding");
	size_t outward = 0, total = 0;
	for (size_t i = 0; i < r.mesh.positions.size(); i += 3) // trunk region: z/x radial check at low height
	{
		float y = r.mesh.positions[i + 1];
		if (y < 0.3f || y > 1.1f) continue; // below first branches (start=0.1*14)
		float rx = r.mesh.positions[i], rz = r.mesh.positions[i + 2];
				total++;
		if (rx * r.mesh.normals[i] + rz * r.mesh.normals[i + 2] > 0) outward++;
	}
	printf("      outward normals: %zu/%zu\n", outward, total);
	CHECK(total > 0 && outward * 10 > total * 9, "trunk normals point outward");

	// --- errors ---
	FuncSpec bad; bad.type = "Trunk"; bad.params = {{"nope", N(1)}};
	CHECK(!generate_tree(bad, ms).ok, "unknown parameter reported as error (no crash)");
	FuncSpec neg; neg.type = "Trunk"; neg.params = {{"length", N(-1)}};
	CHECK(!generate_tree(neg, ms).ok, "core exception (length<=0) reported as error");
	FuncSpec bp; bp.type = "Trunk"; bp.params = {{"length", RND(1, 2)}};
	CHECK(!generate_tree(bp, ms).ok, "property node on plain param rejected");

	// --- growth ---
	FuncSpec g; g.type = "Growth"; g.params = {{"seed", N(3)}, {"iterations", N(5)}, {"enable_lateral_branching", N(1)}};
	FuncSpec tr2 = trunk; tr2.children.clear(); tr2.params["length"] = N(4); tr2.children.push_back(g);
	Result rg = generate_tree(tr2, ms);
	CHECK(rg.ok, ("growth tree ok " + rg.error).c_str());
	printf("      growth: %zu verts\n", rg.mesh.positions.size() / 3);

	// --- leaf ---
	Params lp = {{"m", N(7)}, {"n1", N(2)}, {"n2", N(4)}, {"n3", N(4)}, {"aspect_ratio", N(.7)}, {"margin_type", N(4)}, {"tooth_count", N(7)}, {"tooth_depth", N(.3)},
	             {"enable_venation", N(1)}, {"seed", N(42)}, {"contour_resolution", N(64)}};
	Result rl = generate_leaf(lp);
	CHECK(rl.ok && rl.mesh.indices.size() > 0, ("leaf ok " + rl.error).c_str());
	printf("      leaf: %zu verts, %zu tris, uv=%zu custom0=%zu\n", rl.mesh.positions.size() / 3, rl.mesh.indices.size() / 3, rl.mesh.uvs.size() / 2, rl.mesh.custom0.size() / 4);
	printf(fails ? "\n%d FAILED\n" : "\nALL PASSED\n", fails);
	return fails ? 1 : 0;
}
