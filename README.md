# MTree for Godot

Port of the MTree tree generator to Godot 4: the C++ core is **untouched** (`extension/third_party/mtree`, verified by `MTREE_SOURCE.sha256`; Eigen too); a small GDExtension class `MTreeCore` exposes it; everything else (graph model, editor, mesh building) is GDScript.

## Install (shared between projects)
Copy / symlink / git-submodule **`addons/mtree/`** into any project's `addons/` and enable *Project Settings > Plugins > MTree*.
Graphs are saved as normal resources (`.tres`) in each project, not inside the addon.

## Binaries
No binary is shipped here. Build with GitHub Actions: push this repo, run **build-mtree-extension**, download the `mtree-addon-complete` artifact and unzip over `addons/`. (Local: `git clone --depth 1 --branch 4.3 https://github.com/godotengine/godot-cpp extension/godot-cpp`, then `cd extension && scons platform=linux target=template_debug`.)

## Use
1. Add an **MTreeInstance** node (MeshInstance3D). The **MTree** bottom panel opens with a graph: `Tree Mesher -> Trunk -> Branches -> Branches ...`.
2. Right-side output = children. Link `Random Value` / `Ramp` nodes into grey property sockets. Child order = link creation order (like Blender).
3. Params auto-regenerate (0.3 s debounce). **Bake Mesh...** saves a `.res` you can ship without the native library (e.g. Android export).
4. Vertex data for shaders: CUSTOM0 = radius, stem_id, hierarchy_depth, branch_extent; CUSTOM1 = pivot xyz, phyllotaxis; CUSTOM2 = direction.
5. `Leaf Shape` nodes show a preview leaf beside the tree (`MTreeInstance.get_leaf_mesh(id)` at runtime).

## Regenerate the schema from the Blender add-on
`python3 tools/extract_schema.py <blender-addon>/python_classes` -> `addons/mtree/core/mtree_schema.gd`.

## Tests (no Godot needed)
`extension/tests/test_bridge.cpp`, `test_schema.cpp` (see the workflow `test-core` job).

## Not ported
Blender-only parts: geometry-nodes leaf scattering, viewport crown-shape drawer, Pivot Painter exporters, LOD/billboard leaf tools.
