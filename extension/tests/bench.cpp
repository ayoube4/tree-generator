// Usage: bench tests/schema_defaults.txt   -> generation time per preset and quality level
#include <algorithm>
#include <chrono>
#include <cstdio>
#include <fstream>
#include <map>
#include <sstream>
#include <vector>
#include "../src/mtree_bridge.hpp"
using namespace mtree_bridge;
static Value N(double v) { Value x; x.num = v; return x; }
int main(int argc, char** argv)
{
	std::ifstream in(argv[1]);
	std::map<std::string, Params> g;
	std::string line;
	while (std::getline(in, line)) { std::istringstream ss(line); std::string a, k; double v; ss >> a >> k >> v; g[a][k] = N(v); }
	struct Q { const char* name; int radial, smooth; };
	const Q qs[] = {{"drag (res 8, smooth 1)", 8, 1}, {"final (res 32, smooth 4)", 32, 4}};
	printf("%-8s %-26s %9s %9s %9s\n", "preset", "quality", "min ms", "median ms", "vertices");
	for (const char* p : {"OAK", "PINE", "WILLOW"})
	{
		FuncSpec t; t.type = "Trunk"; t.params = g[std::string("PRESET_Trunk_") + p];
		FuncSpec b; b.type = "Branch"; b.params = g[std::string("PRESET_Branch_") + p];
		auto sub = g.find(std::string("PRESET_SubBranch_") + p);
		if (sub != g.end()) { FuncSpec s; s.type = "Branch"; s.params = sub->second; b.children.push_back(s); }
		t.children.push_back(b);
		for (const Q& q : qs)
		{
			MesherSpec ms; ms.radial_resolution = q.radial; ms.smooth_iterations = q.smooth;
			std::vector<double> times; size_t verts = 0;
			for (int i = 0; i < 7; i++)
			{
				auto t0 = std::chrono::steady_clock::now();
				Result r = generate_tree(t, ms);
				auto t1 = std::chrono::steady_clock::now();
				if (!r.ok) { printf("error: %s\n", r.error.c_str()); return 1; }
				verts = r.mesh.positions.size() / 3;
				times.push_back(std::chrono::duration<double, std::milli>(t1 - t0).count());
			}
			std::sort(times.begin(), times.end());
			printf("%-8s %-26s %9.1f %9.1f %9zu\n", p, q.name, times.front(), times[times.size() / 2], verts);
		}
	}
}
