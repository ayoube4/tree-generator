// Feeds every schema default + every preset value through the bridge: any name mismatch between the
// GDScript schema (extracted from the python classes) and the C++ core would show up as an error.
#include <cstdio>
#include <fstream>
#include <sstream>
#include <map>
#include "../src/mtree_bridge.hpp"
using namespace mtree_bridge;
static Value N(double v) { Value x; x.num = v; return x; }
int main(int argc, char** argv)
{
	std::ifstream in(argv[1]);
	std::map<std::string, Params> groups;
	std::string line;
	while (std::getline(in, line))
	{
		std::istringstream ss(line); std::string g, k; double v; ss >> g >> k >> v;
		groups[g][k] = N(v);
	}
	int fails = 0;
	MesherSpec ms; ms.radial_resolution = 12; ms.smooth_iterations = 1;
	auto trunk_with = [&](const Params& tp, const char* type, const Params& cp) {
		FuncSpec t; t.type = "Trunk"; t.params = tp;
		if (!t.params.count("length")) t.params["length"] = N(6);
		if (type) { FuncSpec c; c.type = type; c.params = cp; t.children.push_back(c); }
		return t;
	};
	auto run = [&](const char* label, const FuncSpec& s) {
		Result r = generate_tree(s, ms);
		printf("%s %-28s %s %s\n", r.ok ? "ok  " : "FAIL", label, r.ok ? "" : r.error.c_str(), r.ok ? "" : "");
		if (!r.ok) fails++;
	};
	run("Trunk defaults", trunk_with(groups["Trunk"], nullptr, {}));
	run("Branch defaults", trunk_with({}, "Branch", groups["Branch"]));
	run("Growth defaults", trunk_with({}, "Growth", groups["Growth"]));
	run("PipeRadius defaults", trunk_with({}, "PipeRadius", groups["PipeRadius"]));
	{ Result r = generate_leaf(groups["Leaf"]); printf("%s Leaf defaults %s\n", r.ok ? "ok  " : "FAIL", r.error.c_str()); fails += !r.ok; }
	for (auto& [g, p] : groups)
	{
		if (g.rfind("PRESET_", 0) != 0) continue;
		if (g.rfind("PRESET_Trunk_", 0) == 0) run(g.c_str(), trunk_with(p, nullptr, {}));
		else if (g.rfind("PRESET_Branch_", 0) == 0 || g.rfind("PRESET_SubBranch_", 0) == 0) run(g.c_str(), trunk_with({}, "Branch", p));
		else if (g.rfind("PRESET_Growth_", 0) == 0) run(g.c_str(), trunk_with({}, "Growth", p));
		else if (g.rfind("PRESET_Leaf_", 0) == 0) { Params pp = p; pp["enable_venation"] = pp.count("enable_venation") ? pp["enable_venation"] : N(0); Result r = generate_leaf(pp); printf("%s %-28s %s\n", r.ok ? "ok  " : "FAIL", g.c_str(), r.error.c_str()); fails += !r.ok; }
	}
	printf(fails ? "%d FAILED\n" : "ALL PASSED\n", fails);
	return fails ? 1 : 0;
}
