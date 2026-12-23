// Godot-independent bridge between plain data (built by the GDExtension glue) and the
// untouched MTree core. Everything here is compiled WITH exceptions; nothing throws out.
#pragma once
#include <map>
#include <string>
#include <vector>

namespace mtree_bridge
{
// A property value: either a plain number/bool, or a Property node (constant/random/ramp).
struct Value
{
	enum Kind { Num, Prop } kind = Num;
	double num = 0.0;                    // Num (bools are 0/1)
	std::string prop_kind;               // Prop: "random" | "ramp" | "constant"
	std::map<std::string, double> prop;  // Prop: min,max | x_min,x_max,y_min,y_max,power | value
};
using Params = std::map<std::string, Value>;

struct FuncSpec
{
	std::string type; // Trunk | Branch | Growth | PipeRadius
	Params params;
	std::vector<FuncSpec> children;
};

struct MesherSpec
{
	int radial_resolution = 32;
	int smooth_iterations = 4;
	bool attributes = true;
};

// Godot-ready geometry (Y-up, clockwise front faces, UV origin top-left).
struct MeshOut
{
	std::vector<float> positions; // xyz
	std::vector<float> normals;   // xyz (smooth, seam-free)
	std::vector<float> uvs;       // uv
	std::vector<int> indices;     // triangles
	std::vector<float> custom0;   // radius, stem_id, hierarchy_depth, branch_extent (leaf: vein_distance,0,0,0)
	std::vector<float> custom1;   // pivot_position.xyz, phyllotaxis_angle
	std::vector<float> custom2;   // direction.xyz, 0
};

struct Result
{
	bool ok = false;
	std::string error;
	MeshOut mesh;
};

Result generate_tree(const FuncSpec& root, const MesherSpec& mesher);
Result generate_leaf(const Params& params);
std::string core_version();
} // namespace mtree_bridge
