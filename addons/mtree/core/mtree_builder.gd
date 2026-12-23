@tool
class_name MTreeBuilder
extends RefCounted

static func native_available() -> bool:
	return ClassDB.class_exists("MTreeCore")


static func create_core() -> Object:
	return ClassDB.instantiate("MTreeCore") if native_available() else null


## Turns a result Dictionary from MTreeCore into an ArrayMesh.
## `into`: reuse an existing ArrayMesh (its surface is replaced in place).
static func build_mesh(res: Dictionary, into: ArrayMesh = null) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = res["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = res["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = res["uvs"]
	arrays[Mesh.ARRAY_INDEX] = res["indices"]
	var flags: int = 0
	if res.has("custom0"):
		# CUSTOM0 = radius, stem_id, hierarchy_depth, branch_extent (leaf: vein_distance)
		# CUSTOM1 = pivot_position.xyz, phyllotaxis_angle      CUSTOM2 = direction.xyz, 0
		arrays[Mesh.ARRAY_CUSTOM0] = res["custom0"]
		arrays[Mesh.ARRAY_CUSTOM1] = res["custom1"]
		arrays[Mesh.ARRAY_CUSTOM2] = res["custom2"]
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
		flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT
	var mesh: ArrayMesh = into if into != null else ArrayMesh.new()
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return mesh
