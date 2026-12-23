# MTree for Godot

Procedural trees: the MTree C++ core (from the Blender add-on) as a GDExtension, edited as a node graph in Godot 4.6+ (including the Android editor).

## Structure
```
addons/mtree/                 <- the only folder a project needs
  plugin.gd                   dock on the right + Focus mode
  mtree_graph_instance.gd     node MTreeGraphInstance: generation, preview, bake, glTF export
  core/mtree_graph.gd         graph data model (saved as resource)
  core/mtree_builder.gd       core result -> ArrayMesh
  core/mtree_schema.gd        GENERATED parameters/defaults/limits/presets
  editor/                     dock UI, drag number field, custom presets
  leaf_cloud/                 MTreeLeafCloud prototype (separate, pure GDScript)
  bin/                        native libraries (built by CI)
extension/                    C++: untouched core (third_party/) + bridge + GDExtension glue, tests
tools/extract_schema.py       regenerates mtree_schema.gd from the Blender add-on
.github/workflows/build.yml   tests + builds Linux / Windows / macOS / Android
```

## Install
Copy `addons/mtree/` into a project, add the binaries (CI artifact `mtree-addon-complete`), enable the plugin.

## Use
Add an **MTreeGraphInstance**, open the **MTree** dock. Controls (auto generate, live preview, threading, generate, save, export) and the status line are in the **Tree Mesher** node.
- Drag a number to change it, tap to type.
- Presets: per node (dropdown, incl. "Save as preset...") and whole trees ("Tree" menu). Custom presets live in the editor data folder, shared by all projects on the device. To delete one, open the save dialog, type its name, press Delete.
- Live preview: while dragging, trunk/branch resolution is capped at 1.5 (approximate shape), full tree on release. Growth nodes are not accelerated.
- glTF export does not carry the CUSTOM0-2 shader channels (radius, ids, pivot, direction); `.res` does.
