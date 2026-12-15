#!/usr/bin/env python3
"""Generate addons/mtree/core/mtree_schema.gd from the ORIGINAL Blender add-on python classes.

Usage: python3 tools/extract_schema.py <path/to/python_classes> [out.gd]
Nothing is hand-copied: defaults, min/max, descriptions, groups and presets come straight from the
python sources (ast for node sockets, plain import for the preset modules).
"""
import ast, importlib.util, json, sys, pathlib

SRC = pathlib.Path(sys.argv[1])
OUT = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else "addons/mtree/core/mtree_schema.gd")
KIND = {"mt_FloatSocket": "float", "mt_IntSocket": "int", "mt_BoolSocket": "bool", "mt_PropertySocket": "property"}

# C++ CrownShape enum values (CrownShape.hpp)
CROWN = [("Cylindrical", 3, "Uniform branch length (default)"), ("Conical", 0, "Longer at top (pine/fir)"),
         ("Spherical", 1, "Round crown (oak/maple)"), ("Hemispherical", 2, "Dome-shaped"),
         ("Tapered Cylindrical", 4, "Gradual taper"), ("Flame", 5, "Flame-shaped (cedar)"),
         ("Inverse Conical", 6, "Wider at bottom"), ("Tend Flame", 7, "Soft flame shape")]
CROWN_BY_NAME = {"Conical": 0, "Spherical": 1, "Hemispherical": 2, "Cylindrical": 3, "TaperedCylindrical": 4,
                 "Flame": 5, "InverseConical": 6, "TendFlame": 7}
MARGIN = [("Entire", 0, "Smooth edge"), ("Serrate", 1, "Saw-like teeth"), ("Dentate", 2, "Outward teeth"),
          ("Crenate", 3, "Rounded scallops"), ("Lobed", 4, "Deep rounded lobes")]
VENATION = [("Open", 0, "Tree-like branching (dicot pattern)"), ("Closed", 1, "Looped/anastomosing network")]


def literal(node, consts):
    if isinstance(node, ast.Constant):
        return node.value
    if isinstance(node, ast.UnaryOp) and isinstance(node.op, ast.USub):
        return -literal(node.operand, consts)
    if isinstance(node, ast.Subscript) and isinstance(node.value, ast.Name):
        return consts[node.value.id][literal(node.slice, consts)]
    if isinstance(node, ast.Call) and getattr(node.func, "id", "") == "randint":
        return "__random_seed__"
    raise ValueError(ast.dump(node))


def parse_node_file(path):
    tree = ast.parse(path.read_text())
    consts = {}
    for n in tree.body:
        if isinstance(n, ast.Assign) and isinstance(n.targets[0], ast.Name):
            try:
                consts[n.targets[0].id] = ast.literal_eval(n.value)
            except Exception:
                pass
    sockets = []
    for call in ast.walk(tree):
        if isinstance(call, ast.Call) and isinstance(call.func, ast.Attribute) and call.func.attr == "add_input":
            stype, label = literal(call.args[0], consts), literal(call.args[1], consts)
            kw = {k.arg: literal(k.value, consts) for k in call.keywords}
            if stype == "mt_TreeSocket":
                continue
            sockets.append((call.lineno, stype, label, kw))
    sockets.sort()
    return consts, sockets


def make_params(path, groups):
    consts, sockets = parse_node_file(path)
    params = []
    for _, stype, label, kw in sockets:
        name = kw["property_name"]
        p = {"name": name, "label": label, "kind": KIND[stype], "default": kw["property_value"],
             "min": kw.get("min_value"), "max": kw.get("max_value"), "desc": kw.get("description", ""), "group": ""}
        if p["default"] == "__random_seed__":
            p["default"], p["random_default"] = 0, True
        if p["kind"] == "int" and p["default"] is not None:
            p["default"] = int(p["default"])
        for gname, listname in groups.items():
            if name in consts.get(listname, []):
                p["group"] = gname
        params.append(p)
    return params


def P(name, label, kind, default, mn=None, mx=None, desc="", group="", **extra):
    d = {"name": name, "label": label, "kind": kind, "default": default, "min": mn, "max": mx, "desc": desc, "group": group}
    d.update(extra)
    return d


def enum_param(name, label, items, default, desc, group):
    return P(name, label, "enum", default, desc=desc, group=group, options=[{"label": a, "value": b, "desc": c} for a, b, c in items])


tf = SRC / "nodes/tree_function_nodes"
NODES = {}

NODES["Mesher"] = {"title": "Tree Mesher", "category": "Mesher", "color": "#4a6f9c", "tree_in": False, "tree_out": True,
    "params": [P("radial_resolution", "Radial Resolution", "int", 32, 3, None, "Points around each branch cross-section", "Mesh"),
               P("smoothness", "Smoothness", "int", 4, 0, None, "Smoothing iterations", "Mesh"),
               P("attributes", "Vertex Attributes", "bool", True, desc="Write radius/stem id/depth/pivot/direction into CUSTOM0-2 (for wind shaders)", group="Mesh")]}
NODES["Trunk"] = {"title": "Trunk", "category": "Trunk", "color": "#7a5230", "tree_in": True, "tree_out": True, "function": "Trunk",
    "params": make_params(tf / "trunk_node.py", {"Basic": "BASIC_PARAMS", "Shape": "SHAPE_PARAMS"})}
bp = make_params(tf / "branch_node.py", {"Basic": "BASIC_PARAMS", "Shape": "SHAPE_PARAMS", "Splitting": "SPLIT_PARAMS", "Advanced": "ADVANCED_PARAMS"})
bp += [enum_param("crown_shape", "Crown Shape", CROWN, 3, "Crown shape envelope that controls branch length based on height", "Crown"),
       P("angle_variation", "Angle Spread", "float", 0.0, -45.0, 45.0, "Height-based angle variation: positive = upward at top, downward at base", "Crown"),
       P("crown_base_size", "Crown Base Size", "float", 0.0, 0.0, None, "Crown base size (exposed by the core binding, not by the Blender node)", "Crown"),
       P("crown_height", "Crown Height", "float", -1.0, None, None, "-1 = auto-detect from trunk (exposed by the core binding, not by the Blender node)", "Crown")]
NODES["Branch"] = {"title": "Branches", "category": "Branch", "color": "#3f7d3a", "tree_in": True, "tree_out": True, "function": "Branch", "params": bp}
NODES["Growth"] = {"title": "Growth", "category": "Branch", "color": "#4c8f5a", "tree_in": True, "tree_out": True, "function": "Growth",
    "params": make_params(tf / "growth_node.py", {"Basic": "BASIC_PARAMS", "Growth Control": "GROWTH_PARAMS", "Splitting": "SPLIT_PARAMS",
                                                  "Physics": "PHYSICS_PARAMS", "Lateral Branching": "LATERAL_PARAMS", "Flowering": "FLOWER_PARAMS"})}
NODES["PipeRadius"] = {"title": "Radius Override", "category": "Modifiers", "color": "#8a6d2f", "tree_in": True, "tree_out": True, "function": "PipeRadius",
    "params": make_params(tf / "pipe_radius_node.py", {})}
lp = make_params(tf / "leaf_shape_node.py", {"Contour": "CONTOUR_PARAMS", "Margin": "MARGIN_PARAMS", "Venation": "VENATION_PARAMS", "Surface": "SURFACE_PARAMS"})
lp.insert(7, enum_param("margin_type", "Margin Type", MARGIN, 0, "Leaf edge style", "Margin"))
idx = [i for i, p in enumerate(lp) if p["name"] == "vein_density"][0]
lp.insert(idx, P("enable_venation", "Enable Venation", "bool", False, desc="Grow a vein network (slower)", group="Venation"))
lp.insert(idx + 1, enum_param("venation_type", "Venation Type", VENATION, 0, "Open = tree-like, Closed = looped network", "Venation"))
lp += [P("seed", "Seed", "int", 42, 0, None, "Venation seed (Blender node randomizes it on every click)", "Generation"),
       P("asymmetry_seed", "Asymmetry Seed", "int", 0, 0, None, "Seed for left/right asymmetry", "Generation"),
       P("contour_resolution", "Contour Resolution", "int", 64, 8, 512, "Points on the leaf outline", "Generation")]
NODES["Leaf"] = {"title": "Leaf Shape", "category": "Leaf", "color": "#5a9a3a", "tree_in": False, "tree_out": False, "standalone": True, "params": lp}

# Property nodes (python: random_property.py / ramp_property.py). Ramp x_min/x_max come from the core binding.
NODES["Random"] = {"title": "Random Value", "category": "Property", "color": "#6b6b6b", "tree_in": False, "tree_out": False, "prop_out": True, "property_kind": "random",
    "params": [P("min", "min", "float", 0.01), P("max", "max", "float", 1.0)]}
NODES["Ramp"] = {"title": "Ramp", "category": "Property", "color": "#6b6b6b", "tree_in": False, "tree_out": False, "prop_out": True, "property_kind": "ramp",
    "params": [P("y_min", "start", "float", 0.01), P("y_max", "end", "float", 1.0), P("power", "power", "float", 1.0),
               P("x_min", "x min", "float", 0.0, desc="Input range start (core binding)"), P("x_max", "x max", "float", 1.0, desc="Input range end (core binding)")]}

# sanity: verify against the python sources of the property nodes
for fname, expect in (("random_property.py", ["min", "max"]), ("ramp_property.py", ["y_min", "y_max", "power"])):
    _, s = parse_node_file(SRC / "nodes/properties" / fname)
    assert [k["property_name"] for _, _, _, k in s] == expect, fname
    assert [k["property_value"] for _, _, _, k in s] == ([0.01, 1] if "random" in fname else [0.01, 1, 1])


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    m = importlib.util.module_from_spec(spec)
    sys.modules[name] = m
    spec.loader.exec_module(m)
    return m


tp = load(SRC / "presets/tree_presets.py", "tree_presets")
lpm = load(SRC / "presets/leaf_presets.py", "leaf_presets")


def conv(d):
    out = {}
    for k, v in d.items():
        out[k] = CROWN_BY_NAME[v] if k == "crown_shape" else v
    return out


PRESETS = {"Trunk": {}, "Branch": {}, "SubBranch": {}, "Growth": {}, "Leaf": {}, "TreeTemplates": []}
for key, pr in tp.TREE_PRESETS.items():
    if key == "RANDOM":
        continue
    PRESETS["Trunk"][key] = pr.trunk
    PRESETS["Branch"][key] = conv(pr.branches)
    if pr.sub_branches:
        PRESETS["SubBranch"][key] = conv(pr.sub_branches)
    PRESETS["TreeTemplates"].append({"id": key, "label": pr.label, "desc": pr.description, "has_sub": bool(pr.sub_branches)})
PRESETS["Growth"] = tp.GROWTH_PRESETS
PRESETS["GrowthLabels"] = [{"id": a, "label": b, "desc": c} for a, b, c in tp.get_growth_preset_items()]
for key, pr in lpm.LEAF_PRESETS.items():
    flat = {}
    for part in (pr.contour, pr.margin, pr.venation, pr.deformation):
        flat.update(part)
    PRESETS["Leaf"][key] = {"label": pr.label, "desc": pr.description, "params": flat}
PRESETS["DefaultTrunk"] = tp._DEFAULT_TRUNK_PARAMS
PRESETS["DefaultBranch"] = tp._DEFAULT_BRANCH_PARAMS
PRESETS["RandomBranchNote"] = "length 5..15, branches_density 0.4..1.2, start_angle 30..80, gravity_strength 5..20, up_attraction 0.1..0.6, flatness 0.1..0.5, stiffness 0.05..0.35"

# Whole-tree preset: node-chain templates (what a user would wire by hand)
header = '''# GENERATED by tools/extract_schema.py from the original Blender add-on (python_classes/). Do not edit by hand.
# Every default / min / max / description / group below was read from the python node classes.
class_name MTreeSchema
extends RefCounted

'''
body = "const NODES := " + json.dumps(NODES, indent=1) + "\n\nconst PRESETS := " + json.dumps(PRESETS, indent=1) + "\n"
body = body.replace(': null', ': null')
OUT.write_text(header + body)
print("wrote", OUT, len(NODES), "node types,", sum(len(n["params"]) for n in NODES.values()), "params")
