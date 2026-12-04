@tool
@icon("res://addons/world_25d/icons/tile_map_layer_25d.svg")
class_name TileMapLayer25D extends TileMapLayer
## A TileMapLayer that also builds 3D collision: GridMap blocks from the "Item" custom data, and
## (with extrude_physics) 3D walls from the 2D physics polygons. The whole native TileMapLayer API
## stays the same. The height level is z_index / 10.
## GridMap cells are 1×1×1 blocks on the layer origin. Extruded walls are 1 block tall.
##
## A collision with the GridMap or the extrusion maps to this node through
## CollisionObject25D.from_3d(), so gameplay code can test `collider is TileMapLayer25D`.
## collision_layer and collision_mask are 3D layers (the GridMap names). The 2D tile physics is
## off at runtime while disable_2d_collision is on.
##
## Not mirrored: get_coords_for_body_rid() takes only 2D RIDs (a native method cannot be overridden).

## The GridMap of the blocks. Read-only. See get_grid_map().
var grid_map : GridMap
## The StaticBody3D of the extruded walls. Read-only. See get_extrusion().
var extrusion : StaticBody3D
var _dirty := true
var _built_level := 0

## Size of one GridMap cell, in blocks. X is east, Y is up, and Z is south.
const CELL_SIZE: Vector3 = Vector3(1, 1, 1)
## Height of each extruded wall above the floor at the layer's level, in blocks.
const WALL_HEIGHT: float = 1.0

#region TileMapLayer25D Exports

## MeshLibrary of the GridMap blocks. A tile's String custom data layer "Item" names the item.
## An empty name places no block. A name the library does not contain prints a warning.
## An int "Item" layer is the old index format: its unset value 0 is the item Block.
@export var mesh_library : MeshLibrary:
	set(library):
		if grid_map: grid_map.mesh_library = library
		mesh_library = library
		_dirty = true

@export_group("Extrusion")
## Builds a 3D wall from every 2D physics polygon of every used tile, on this layer's level.
## Tile flip and transpose apply. A polygon with fewer than 3 points is skipped.
## Each wall is 1 block tall.
@export var extrude_physics: bool = false:
	set(value):
		extrude_physics = value
		_dirty = true
## 3D collision layer of the walls. 0 uses collision_layer, the same layer as the blocks.
@export_flags_3d_physics var extrusion_layer: int = 0:
	set(value):
		extrusion_layer = value
		if extrusion: extrusion.collision_layer = value if value != 0 else collision_layer
## If on, the 2D physics of this layer is off at runtime, so only the 3D blocks and walls collide.
## The editor keeps the 2D polygons, so they can still be edited.
@export var disable_2d_collision: bool = true:
	set(value):
		disable_2d_collision = value
		if is_node_ready() and not Engine.is_editor_hint(): collision_enabled = not value

@export_group("Collision")
## 3D layers of the GridMap blocks. The walls use these layers while extrusion_layer is 0.
@export_flags_3d_physics var collision_layer: int = 1:
	set(value):
		if grid_map: grid_map.collision_layer = value
		if extrusion and extrusion_layer == 0: extrusion.collision_layer = value
		collision_layer = value
## 3D layers that the GridMap blocks and the extruded walls scan for collisions.
@export_flags_3d_physics var collision_mask: int = 1:
	set(value):
		if grid_map: grid_map.collision_mask = value
		if extrusion: extrusion.collision_mask = value
		collision_mask = value

#endregion

func _ready() -> void:
	if not tile_set:
		set_y_sort_enabled(true)
		tile_set = TileSet.new()
		TileMapBuilder25D.add_item_layer(tile_set)
	if disable_2d_collision and not Engine.is_editor_hint(): collision_enabled = false
	grid_map = GridMap.new()
	grid_map.set_name("GridMap")
	add_child(grid_map)
	move_child(grid_map, 0)
	
	grid_map.mesh_library = mesh_library
	grid_map.cell_size = CELL_SIZE
	grid_map.collision_layer = collision_layer
	grid_map.collision_mask = collision_mask
	grid_map.set_meta(CollisionObject25D.OWNER_META, self)
	
	extrusion = StaticBody3D.new()
	extrusion.set_name(TileMapBuilder25D.EXTRUSION_NAME)
	extrusion.collision_layer = extrusion_layer if extrusion_layer != 0 else collision_layer
	extrusion.collision_mask = collision_mask
	extrusion.set_meta(CollisionObject25D.OWNER_META, self)
	add_child(extrusion)
	move_child(extrusion, 1)
	
	changed.connect(_mark_dirty)
	_sync_origin()
	update_grid_map()

func _process(_delta: float) -> void:
	_sync_origin()
	if _built_level != get_level(): _dirty = true
	if _dirty: update_grid_map()

## The GridMap of the blocks, for NavigationRegion25D and checks.
func get_grid_map() -> GridMap:
	return grid_map


## The StaticBody3D of the extruded walls, for NavigationRegion25D and checks.
func get_extrusion() -> StaticBody3D:
	return extrusion


## The floor this layer stands on. Level L is z_index / 10.
func get_level() -> int:
	return z_index / CollisionObject25D.Z_STEP

func _mark_dirty() -> void:
	_dirty = true

## Called by the engine when cells change, in the editor and at runtime.
## The "changed" signal does not fire for set_cell() at runtime.
func _update_cells(_coords: Array[Vector2i], _forced_cleanup: bool) -> void:
	_dirty = true

func _sync_origin() -> void:
	if not tile_set: return
	var origin := TileMapBuilder25D.origin_3d(self, tile_set.tile_size)
	# A write to Node3D.position always notifies, so the editor would redraw every frame.
	if grid_map and not grid_map.position.is_equal_approx(origin): grid_map.position = origin
	if extrusion and not extrusion.position.is_equal_approx(origin): extrusion.position = origin

func update_grid_map() -> void:
	_dirty = false
	if not grid_map: return
	grid_map.clear()
	if extrusion: TileMapBuilder25D.clear_extrusion(extrusion)
	_built_level = get_level()
	TileMapBuilder25D.fill_grid_map(grid_map, self, _built_level, mesh_library)
	if extrude_physics and extrusion: TileMapBuilder25D.fill_extrusion(extrusion, self, _built_level, WALL_HEIGHT)
