@tool
@icon("res://addons/world_25d/icons/node_25d.svg")
class_name CollisionObject25D extends Node2D
## Base of every 2.5D body and area. The API is like CollisionObject2D, but a hidden 3D node
## (`core`) does the physics. 1 block = 1 tile = `tile_size` px.
##
## Units (the same for every 2.5D class):
## - `position` / `global_position`: px, where the node draws. x = X, y = Z - height (in tiles).
## - Ground position: px on the ground plane under the node (X, Z). See get_ground_position().
## - `height`: blocks above the ground (3D Y). The core origin is at the feet.
## - `collision_layer` / `collision_mask`: 3D layer bits.
##
## Not mirrored: input_pickable, input_event, mouse_entered/exited, mouse_shape_*, get_rid()
## (use get_rid_3d()), the shape-owner API (use CollisionShape25D children).
## 2D rotation and scale do not rotate or scale the 3D shapes.

## Bodies whose heights differ by this much or more are not on the same level (see same_level()).
const SAME_LEVEL_TOLERANCE: float = 0.75
## Draw-order gap between height levels. A body at height H draws at z = H * Z_STEP + 2.
const Z_STEP: int = 10
const OWNER_META := &"owner_25d"

## The hidden 3D node. Read-only.
var core: CollisionObject3D
var _last_synced: Vector2 = Vector2(INF, INF)

## How many pixels are 1 block.
@export var tile_size: int = 16:
	set(size):
		if size > 0: tile_size = size

## Height of the feet above the ground, in blocks. Setting it keeps the ground position.
@export_custom(PROPERTY_HINT_NONE, "suffix:blocks") var height: float = 0.0:
	set(value):
		height = value
		if core:
			core.position.y = value
			update_pos()
	get():
		return core.position.y if core else height

## Rounds the drawn position to whole pixels after each sync, against pixel-art jitter.
## The core does not move.
@export var pixel_snap: bool = false
## Rotation of the core, in radians. 2D rotation does not affect the core.
@export_custom(PROPERTY_HINT_RANGE, "-360,360,0.1,or_less,or_greater,radians") var rotation_3d: Vector3 = Vector3.ZERO:
	set(value):
		rotation_3d = value
		if core: core.rotation = value

@export_group("Collision")
## 3D layers of the core.
@export_flags_3d_physics var collision_layer: int = 1:
	set(value):
		collision_layer = value
		if core: core.collision_layer = value
## 3D layers that the core collides with.
@export_flags_3d_physics var collision_mask: int = 1:
	set(value):
		collision_mask = value
		if core: core.collision_mask = value
@export var collision_priority: float = 1.0:
	set(value):
		collision_priority = value
		if core: core.collision_priority = value
@export var disable_mode: CollisionObject3D.DisableMode = CollisionObject3D.DISABLE_MODE_REMOVE:
	set(value):
		disable_mode = value
		if core: core.disable_mode = value


## Not shown. pixel_snap, rotation_3d, and disable_mode stay at their defaults.
func _validate_property(property: Dictionary) -> void:
	if String(property.name) in ["pixel_snap", "rotation_3d", "disable_mode"]:
		property.usage &= ~PROPERTY_USAGE_EDITOR


func _ready() -> void:
	set_y_sort_enabled(true)
	_init_core()
	for child: Node in get_children():
		if child is CollisionShape25D and not is_placeholder(child): (child as CollisionShape25D).attach()
	# The saved z is not the draw order. Height is. A fresh scene open used to leave the
	# serialized z (often 1) in place until the node was dragged.
	z_index = z_index_for_height(height)
	if not Engine.is_editor_hint():
		_last_synced = _get_position_2d()
		set_notify_transform(true)


## A write to `position` or `global_position` at runtime moves the core there and keeps the height,
## as a write moves a built-in body. A parent move does the same.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		_apply_position_write()


## Moves the core to a 2D position written since the last sync. The transform notification of a
## CanvasItem is deferred, so a physics move must call this first or the sync loses the write.
func _apply_position_write() -> void:
	if Engine.is_editor_hint() or not core or not is_inside_tree():
		return
	var written := global_position
	if written.is_equal_approx(_last_synced):
		return
	core.position = _unproject(written, core.position.y)
	update_pos()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		if not core: _init_core()
		var position_2d := _get_position_2d()
		if not position_2d.is_equal_approx(_project(core.position)):
			_move_to_pixel(position_2d)
		else:
			var drawn_z := z_index_for_height(core.position.y)
			if z_index != drawn_z:
				z_index = drawn_z


## Editor drag. The pixel is the line `_unproject` draws. The first upward floor on physics
## layer 1 (the volume blocks) becomes the height, and `update_pos` writes the z from it.
## A wall face is skipped. A miss keeps the current height.
func _move_to_pixel(position_2d: Vector2) -> void:
	var at_height := core.position.y
	var floor_y := _floor_y_at_pixel(position_2d)
	if not is_nan(floor_y):
		at_height = floor_y
	core.position = _unproject(position_2d, at_height)
	height = at_height


## Y of the first upward floor along the screen pixel, or NAN when the ray hits nothing.
## Cast from a high height to a low one so the deck drawn at that pixel is the first hit.
func _floor_y_at_pixel(position_2d: Vector2) -> float:
	const RAY_TOP := 32.0
	const RAY_BOTTOM := -2.0
	const MAX_FACES := 8
	const UP_Y := 0.01
	const BLOCK_LAYER := 1
	if not core or not core.is_inside_tree():
		return NAN
	var world := core.get_world_3d()
	if world == null:
		return NAN
	var space := world.direct_space_state
	var from := _unproject(position_2d, RAY_TOP)
	var to := _unproject(position_2d, RAY_BOTTOM)
	var direction := to - from
	if direction.length_squared() < 0.0001:
		return NAN
	direction = direction.normalized()
	var exclude := _placement_exclude()
	var start := from
	for _face in MAX_FACES:
		var query := PhysicsRayQueryParameters3D.create(start, to, BLOCK_LAYER, exclude)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return NAN
		var normal: Vector3 = hit.normal
		var hit_pos: Vector3 = hit.position
		if normal.y > UP_Y:
			return snappedf(hit_pos.y, 0.01)
		start = hit_pos + direction * 0.05
	return NAN


## Body RIDs to ignore. Characters sit on the block layer too, and a placement ray should
## hit the floor rather than another sprite.
func _placement_exclude() -> Array[RID]:
	var exclude: Array[RID] = []
	var tree := get_tree()
	var root: Node = self
	if tree:
		if Engine.is_editor_hint() and tree.edited_scene_root:
			root = tree.edited_scene_root
		elif tree.current_scene:
			root = tree.current_scene
		else:
			root = tree.root
	_collect_placement_exclude(root, exclude)
	return exclude


func _collect_placement_exclude(node: Node, exclude: Array[RID]) -> void:
	if node is CollisionObject25D and not is_placeholder(node):
		var body := (node as CollisionObject25D).core
		if body and body.get_rid().is_valid():
			exclude.append(body.get_rid())
	for child in node.get_children():
		_collect_placement_exclude(child, exclude)


#region Collision API
func set_collision_layer_value(layer_number: int, value: bool) -> void:
	collision_layer = _set_bit(collision_layer, layer_number, value)


func get_collision_layer_value(layer_number: int) -> bool:
	return collision_layer & (1 << (layer_number - 1)) != 0


func set_collision_mask_value(layer_number: int, value: bool) -> void:
	collision_mask = _set_bit(collision_mask, layer_number, value)


func get_collision_mask_value(layer_number: int) -> bool:
	return collision_mask & (1 << (layer_number - 1)) != 0


## The 3D RID of the core. There is no get_rid(): a 3D RID must not go to PhysicsServer2D.
func get_rid_3d() -> RID:
	return core.get_rid() if core else RID()


## The 2.5D node that owns a 3D body or area, or the node itself if no 2.5D node owns it.
static func from_3d(node: Object) -> Object:
	if node and node.has_meta(OWNER_META):
		var owner_25d: Object = node.get_meta(OWNER_META)
		if is_instance_valid(owner_25d): return owner_25d
	return node


## True in the editor for a node whose script is not @tool, for example a 2.5D subclass without
## @tool. The editor gives such a node a placeholder script instance: its exported properties can
## be read, but a call to a script method or a read of a non-exported member is an error.
## Editor (@tool) code must check this before it uses another 2.5D node.
static func is_placeholder(node: Object) -> bool:
	if not Engine.is_editor_hint() or not node: return false
	var script := node.get_script() as Script
	return script != null and not script.is_tool()


func _set_bit(bits: int, layer_number: int, value: bool) -> int:
	var bit := 1 << (layer_number - 1)
	return (bits | bit) if value else (bits & ~bit)
#endregion


#region Position and height
func get_height() -> float:
	return height


func set_height(value: float) -> void:
	height = value


## Position of the feet on the ground plane, in px. It ignores the height.
func get_ground_position() -> Vector2:
	if not core: return _get_position_2d() + Vector2(0.0, height * tile_size)
	return Vector2(core.position.x, core.position.z) * tile_size


## Position of the feet in 3D, in blocks.
func get_ground_position_3d() -> Vector3:
	if not core:
		var ground := get_ground_position() / tile_size
		return Vector3(ground.x, height, ground.y)
	return core.global_position


## Puts the feet at a drawn 2D global position and a height in blocks, without physics.
## A null height keeps the current height.
func teleport(position_2d: Vector2, new_height: Variant = null) -> void:
	var h := height
	if new_height != null and not is_nan(float(new_height)):
		h = float(new_height)
	if not core:
		_set_position_2d(position_2d)
		height = h
		return
	core.position = _unproject(position_2d, h)
	update_pos()


## True if two nodes (for example a hitbox and a hurtbox) are near the same height. See height_of().
static func same_level(a: Node, b: Node) -> bool:
	return absf(height_of(a) - height_of(b)) < SAME_LEVEL_TOLERANCE


## The areas that overlap `area` and are near its height. It accepts an Area2D or an Area25D.
static func same_level_areas(area: Node) -> Array:
	var result: Array = []
	for other: Node in area.call("get_overlapping_areas"):
		if same_level(area, other): result.append(other)
	return result


## Height of a node in blocks: the height of its nearest 2.5D ancestor (or itself).
## A map area has no ancestor. Its z_index is the body band, the same numbers a body draws at.
static func height_of(node: Node) -> float:
	var curr: Node = node
	while curr:
		# The property, not get_height(): a placeholder (see is_placeholder()) has only properties.
		if curr is CollisionObject25D: return (curr as CollisionObject25D).height
		curr = curr.get_parent()
	return _height_from_drawn_z(node)


## A body at height H draws at z = H * Z_STEP + 2. A prompt placed on that z is at height H.
static func _height_from_drawn_z(node: Node) -> float:
	if node is not CanvasItem:
		return 0.0
	var z := 0
	var item := node as CanvasItem
	while item:
		z += item.z_index
		if not item.z_as_relative:
			break
		item = item.get_parent() as CanvasItem
	return (float(z) - 2.0) / float(Z_STEP)


## Walks up the parent chain and returns the first 2.5D ancestor, or null.
static func find_parent_25d(node: Node) -> CollisionObject25D:
	var curr: Node = node.get_parent()
	while curr:
		if curr is CollisionObject25D: return curr as CollisionObject25D
		curr = curr.get_parent()
	return null
#endregion


#region Draw order
## Writes the 2D position from the core and sets z_index from the height.
func update_pos() -> void:
	_set_position_2d(_project(core.position))
	z_index = z_index_for_height(core.position.y)


## The z_index of a node that stands at a height (in blocks). Clamped to the canvas range:
## a body that falls with nothing under it must not spam the renderer.
func z_index_for_height(at_height: float) -> int:
	var z := int(snappedf(at_height, 0.01) * Z_STEP + 2)
	return clampi(z, RenderingServer.CANVAS_ITEM_Z_MIN, RenderingServer.CANVAS_ITEM_Z_MAX)
#endregion


#region Shapes
## Adds a CollisionShape3D to the core, with a local position in blocks from the feet.
func add_shape_3d(shape: Shape3D, local_position: Vector3, shape_name: String = "") -> CollisionShape3D:
	if not core: return null
	var node := CollisionShape3D.new()
	if not shape_name.is_empty(): node.name = shape_name
	node.shape = shape
	node.position = local_position
	core.add_child(node)
	return node


## Adds a box that stands on the feet, with a footprint in px and a height in blocks.
func _add_box_shape(size_px: Vector2, box_height: float) -> void:
	var box := BoxShape3D.new()
	box.size = Vector3(size_px.x / tile_size, box_height, size_px.y / tile_size)
	add_shape_3d(box, Vector3(0.0, box_height / 2.0, 0.0))


## True if the node has a CollisionShape25D child.
func has_shape_child() -> bool:
	for child: Node in get_children():
		if child is CollisionShape25D: return true
	return false
#endregion


#region Core
func _create_core() -> CollisionObject3D:
	return StaticBody3D.new()


func _init_core() -> void:
	if core and is_instance_valid(core): return
	var start_height: float = height
	var position_2d := _get_position_2d()
	core = _create_core()
	core.set_meta(OWNER_META, self)
	core.disable_mode = disable_mode
	core.collision_layer = collision_layer
	core.collision_mask = collision_mask
	core.collision_priority = collision_priority
	core.rotation = rotation_3d
	# Before add_child: an AnimatableBody3D with sync_to_physics reverts a later write until the physics step.
	core.position = _unproject(position_2d, start_height)
	add_child(core)
	move_child(core, 0)


## The drawn 2D position of a 3D point, in px.
func _project(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z - point.y) * tile_size


## The 3D point, in blocks, at a height that draws at a 2D position. The inverse of _project().
func _unproject(position_2d: Vector2, at_height: float) -> Vector3:
	return Vector3(position_2d.x / tile_size, at_height, position_2d.y / tile_size + at_height)


## The 2.5D owners of 3D bodies or areas (see from_3d()), one entry for each owner.
func _owners(nodes: Array) -> Array[Node]:
	var result: Array[Node] = []
	for node: Node in nodes:
		var owner_25d := from_3d(node) as Node
		if owner_25d and not result.has(owner_25d): result.append(owner_25d)
	return result


func _get_position_2d() -> Vector2:
	return global_position if is_inside_tree() else position


func _set_position_2d(value: Vector2) -> void:
	if pixel_snap and not Engine.is_editor_hint(): value = value.round()
	if is_inside_tree():
		_last_synced = value
		global_position = value
	else:
		position = value
#endregion
