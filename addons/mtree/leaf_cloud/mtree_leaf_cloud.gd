@tool
class_name MTreeLeafCloud
extends MeshInstance3D
## Covers a source mesh with textured leaf cards (quads) -> a "fluffy" canopy in ONE mesh / ONE draw call.
## Pure GDScript (no native library needed), deterministic from the seed, regenerated live.
##
## Quick test: Source Mesh = new SphereMesh, Leaf Texture = leaf_cloud/sample_leaf.png.
## Place this node at the same transform as your canopy mesh (it uses its own transform).

@export_group("Source")
## Surface to cover (any Mesh with triangle surfaces: SphereMesh, ArrayMesh, imported mesh...).
@export var source_mesh: Mesh:
	set(v):
		source_mesh = v
		_changed()
## Leaf image with transparent background.
@export var leaf_texture: Texture2D:
	set(v):
		leaf_texture = v
		_update_material()
		_changed()
## If the texture is an atlas of several leaves: columns x rows (a random cell per card).
@export_range(1, 16, 1) var atlas_columns: int = 1:
	set(v):
		atlas_columns = v
		_changed()
@export_range(1, 16, 1) var atlas_rows: int = 1:
	set(v):
		atlas_rows = v
		_changed()

@export_group("Cards")
## Number of leaf cards. 4 vertices each, still one draw call.
@export_range(1, 20000, 1, "or_greater") var count: int = 1500:
	set(v):
		count = v
		_changed()
## Card width range (world units).
@export_range(0.01, 2.0, 0.01, "or_greater") var size_min: float = 0.25:
	set(v):
		size_min = v
		_changed()
@export_range(0.01, 2.0, 0.01, "or_greater") var size_max: float = 0.4:
	set(v):
		size_max = v
		_changed()
## Card height follows the texture (cell) proportions; off = square cards.
@export var keep_texture_aspect: bool = true:
	set(v):
		keep_texture_aspect = v
		_changed()
## Minimum distance between card centres (0 = off). Gives more even coverage, may produce fewer cards than Count.
@export_range(0.0, 1.0, 0.01, "or_greater") var min_distance: float = 0.0:
	set(v):
		min_distance = v
		_changed()
@export var random_seed: int = 1:
	set(v):
		random_seed = v
		_changed()

@export_group("Orientation")
## 0 = cards face random directions (fluffy), 1 = cards lie flat on the surface (scales).
@export_range(0.0, 1.0, 0.01) var normal_alignment: float = 0.4:
	set(v):
		normal_alignment = v
		_changed()
## Random rotation of each card around its own axis (0..1 = up to a half turn each side).
@export_range(0.0, 1.0, 0.01) var roll: float = 1.0:
	set(v):
		roll = v
		_changed()
## Push cards out along the surface normal (negative = sink into the mesh).
@export_range(-1.0, 1.0, 0.01, "or_greater", "or_less") var offset: float = 0.0:
	set(v):
		offset = v
		_changed()
## Lighting normals: 0 = each card's own normal (harsh), 1 = the source surface normal (soft, canopy-like shading).
@export_range(0.0, 1.0, 0.01) var normal_from_surface: float = 0.8:
	set(v):
		normal_from_surface = v
		_changed()

@export_group("Color")
@export var color_a: Color = Color(1, 1, 1):
	set(v):
		color_a = v
		_changed()
@export var color_b: Color = Color(0.72, 0.84, 0.62):
	set(v):
		color_b = v
		_changed()
## Pixels with alpha below this are discarded.
@export_range(0.0, 1.0, 0.01) var alpha_cutoff: float = 0.5:
	set(v):
		alpha_cutoff = v
		_update_material()

@export_group("Generation")
@export var auto_generate: bool = true
@export var generate_on_ready: bool = true
@export_range(0, 1000, 10, "suffix:ms") var min_interval_ms: int = 60
## Tick to regenerate now.
@export var generate_now: bool = false:
	set(value):
		if value and is_inside_tree():
			generate()
## Last generation result. Editable only so it can be selected and copied.
@export_multiline var info: String = ""

@export_group("Bake")
@export var bake_path: String = "res://baked_leaves.res"
## Tick to save the current leaf mesh (with its material) to Bake Path.
@export var bake_now: bool = false:
	set(value):
		if value:
			_bake()

var _mesh: ArrayMesh
var _material: StandardMaterial3D
var _last_arrays: Array = []
var _queued: bool = false
var _last_gen_ms: int = 0


func _validate_property(property: Dictionary) -> void:
	if property.name == "info":
		property.usage = PROPERTY_USAGE_EDITOR
	elif property.name == "mesh":
		# hidden + not saved (see MTreeGraphInstance: assigning meshes in the editor is expensive, and the cards are
		# regenerated from the seed anyway). Use Bake to keep a fixed mesh.
		property.usage = PROPERTY_USAGE_NONE


func _ready() -> void:
	_update_material()
	if generate_on_ready:
		generate()


# ------------------------------------------------------------------ update plumbing
func _changed() -> void:
	if not auto_generate or not is_inside_tree() or _queued:
		return
	_queued = true  # several property changes in one frame -> one generation
	var wait := min_interval_ms - (Time.get_ticks_msec() - _last_gen_ms)
	if wait <= 0:
		_flush.call_deferred()
	else:
		get_tree().create_timer(wait / 1000.0).timeout.connect(_flush)


func _flush() -> void:
	_queued = false
	generate()


func _update_material() -> void:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED  # cards are visible from both sides
		_material.vertex_color_use_as_albedo = true
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		_material.roughness = 1.0
	_material.albedo_texture = leaf_texture
	_material.alpha_scissor_threshold = alpha_cutoff


# ------------------------------------------------------------------ generation
func generate() -> void:
	_last_gen_ms = Time.get_ticks_msec()
	if source_mesh == null:
		info = "Set a Source Mesh (e.g. a SphereMesh)."
		return
	var t0 := Time.get_ticks_usec()
	var src := _collect_triangles(source_mesh)
	if src.is_empty():
		info = "Source mesh has no triangle surface."
		return
	var arrays := _build_cards(src)
	if arrays.is_empty():
		info = "No cards generated (min_distance too large?)."
		return
	var verts: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	_last_arrays = arrays
	# update ONE ArrayMesh in place (assigning a new mesh makes the editor rebuild the Inspector)
	var first := _mesh == null
	if first:
		_mesh = ArrayMesh.new()
	_mesh.clear_surfaces()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_mesh.surface_set_material(0, _material)
	if first or mesh != _mesh:
		mesh = _mesh
	info = "%d cards | %d vertices | %d triangles | 1 draw call | %.1f ms" % [
		verts / 4, verts, verts / 2, (Time.get_ticks_usec() - t0) / 1000.0]


## Triangles of every surface with per-corner normals and cumulative areas (for area-weighted sampling).
func _collect_triangles(m: Mesh) -> Dictionary:
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	var c := PackedVector3Array()
	var na := PackedVector3Array()
	var nb := PackedVector3Array()
	var nc := PackedVector3Array()
	var cum := PackedFloat32Array()
	var total := 0.0
	for s in m.get_surface_count():
		if m.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			continue
		var arr := m.surface_get_arrays(s)
		if arr.is_empty():
			continue
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: Variant = arr[Mesh.ARRAY_NORMAL]
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		var has_n: bool = norms is PackedVector3Array and (norms as PackedVector3Array).size() == verts.size()
		var has_i: bool = idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0
		var tri_count: int = ((idx as PackedInt32Array).size() if has_i else verts.size()) / 3
		for t in tri_count:
			var i0: int = idx[t * 3] if has_i else t * 3
			var i1: int = idx[t * 3 + 1] if has_i else t * 3 + 1
			var i2: int = idx[t * 3 + 2] if has_i else t * 3 + 2
			var p0 := verts[i0]
			var p1 := verts[i1]
			var p2 := verts[i2]
			var cr := (p1 - p0).cross(p2 - p0)
			var area := cr.length() * 0.5
			if area < 0.0000001:
				continue
			total += area
			cum.append(total)
			a.append(p0)
			b.append(p1)
			c.append(p2)
			if has_n:
				na.append(norms[i0])
				nb.append(norms[i1])
				nc.append(norms[i2])
			else:
				var fn := -cr.normalized()  # clockwise front faces: outward = -cross
				na.append(fn)
				nb.append(fn)
				nc.append(fn)
	if cum.is_empty():
		return {}
	return {"a": a, "b": b, "c": c, "na": na, "nb": nb, "nc": nc, "cum": cum, "total": total}


func _random_unit(rng: RandomNumberGenerator) -> Vector3:
	var z := rng.randf_range(-1.0, 1.0)
	var ang := rng.randf_range(0.0, TAU)
	var r := sqrt(maxf(1.0 - z * z, 0.0))
	return Vector3(r * cos(ang), r * sin(ang), z)


func _build_cards(src: Dictionary) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	var cum: PackedFloat32Array = src["cum"]
	var total: float = src["total"]

	# 1) sample points on the surface (area weighted), optionally keeping a minimum distance
	var pts := PackedVector3Array()
	var nrm := PackedVector3Array()
	var grid: Dictionary = {}
	var cell := maxf(min_distance, 0.0001)
	var tries := 0
	var max_tries := count * (12 if min_distance > 0.0 else 1)
	while pts.size() < count and tries < max_tries:
		tries += 1
		var r := rng.randf() * total
		var lo := 0
		var hi := cum.size() - 1
		while lo < hi:
			var mid := (lo + hi) >> 1
			if cum[mid] < r:
				lo = mid + 1
			else:
				hi = mid
		var s := sqrt(rng.randf())
		var u := 1.0 - s
		var v := rng.randf() * s
		var w := 1.0 - u - v
		var p: Vector3 = (src["a"] as PackedVector3Array)[lo] * u + (src["b"] as PackedVector3Array)[lo] * v + (src["c"] as PackedVector3Array)[lo] * w
		var n: Vector3 = ((src["na"] as PackedVector3Array)[lo] * u + (src["nb"] as PackedVector3Array)[lo] * v + (src["nc"] as PackedVector3Array)[lo] * w).normalized()
		if min_distance > 0.0:
			var key := Vector3i(floori(p.x / cell), floori(p.y / cell), floori(p.z / cell))
			if _too_close(grid, key, p, min_distance):
				continue
			if not grid.has(key):
				grid[key] = []
			grid[key].append(p)
		pts.append(p)
		nrm.append(n)
	var n_cards := pts.size()
	if n_cards == 0:
		return []

	# 2) card geometry
	var aspect := 1.0
	if keep_texture_aspect and leaf_texture != null:
		var cw := float(leaf_texture.get_width()) / float(atlas_columns)
		var ch := float(leaf_texture.get_height()) / float(atlas_rows)
		if cw > 0.0:
			aspect = ch / cw
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	verts.resize(n_cards * 4)
	normals.resize(n_cards * 4)
	uvs.resize(n_cards * 4)
	colors.resize(n_cards * 4)
	indices.resize(n_cards * 6)
	var cols := maxi(atlas_columns, 1)
	var rows := maxi(atlas_rows, 1)
	for i in n_cards:
		var n_surf: Vector3 = nrm[i]
		# card plane normal: random direction pulled toward the surface normal, always facing outward
		var dir := _random_unit(rng).lerp(n_surf, normal_alignment).normalized()
		if dir.dot(n_surf) < 0.0:
			dir = -dir
		var ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
		var right := ref.cross(dir).normalized()
		var up := dir.cross(right)
		var ang := rng.randf_range(-1.0, 1.0) * roll * PI * 0.5
		right = right.rotated(dir, ang)
		up = up.rotated(dir, ang)

		var width := rng.randf_range(minf(size_min, size_max), maxf(size_min, size_max))
		var hw := width * 0.5
		var hh := width * aspect * 0.5
		var centre: Vector3 = pts[i] + n_surf * offset
		var b := i * 4
		verts[b] = centre - right * hw - up * hh
		verts[b + 1] = centre - right * hw + up * hh
		verts[b + 2] = centre + right * hw + up * hh
		verts[b + 3] = centre + right * hw - up * hh

		var nn := dir.lerp(n_surf, normal_from_surface).normalized()
		var cell_i := rng.randi_range(0, cols * rows - 1)
		var u0 := float(cell_i % cols) / cols
		var v0 := float(cell_i / cols) / rows
		var u1 := u0 + 1.0 / cols
		var v1 := v0 + 1.0 / rows
		uvs[b] = Vector2(u0, v1)
		uvs[b + 1] = Vector2(u0, v0)
		uvs[b + 2] = Vector2(u1, v0)
		uvs[b + 3] = Vector2(u1, v1)
		var col := color_a.lerp(color_b, rng.randf())
		for k in 4:
			normals[b + k] = nn
			colors[b + k] = col
		var ii := i * 6
		indices[ii] = b
		indices[ii + 1] = b + 1
		indices[ii + 2] = b + 2
		indices[ii + 3] = b
		indices[ii + 4] = b + 2
		indices[ii + 5] = b + 3

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


func _too_close(grid: Dictionary, key: Vector3i, p: Vector3, dist: float) -> bool:
	var d2 := dist * dist
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			for dz in range(-1, 2):
				var k := Vector3i(key.x + dx, key.y + dy, key.z + dz)
				if grid.has(k):
					for q in grid[k]:
						if p.distance_squared_to(q) < d2:
							return true
	return false


func _bake() -> void:
	if _last_arrays.is_empty():
		info = "Nothing to bake yet."
		return
	var baked := ArrayMesh.new()
	baked.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _last_arrays)
	baked.surface_set_material(0, _material)
	var err := ResourceSaver.save(baked, bake_path)
	info = ("Baked to %s" % bake_path) if err == OK else ("Bake failed (error %d)" % err)
