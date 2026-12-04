@tool
class_name PhysicsBody25D extends CollisionObject25D
## Base of the 2.5D bodies, like PhysicsBody2D. `motion` vectors are on the ground plane in px.
## The extra last argument `motion_height` is a vertical motion in blocks.

## The capsule of a 1-block character is this much shorter than 1 block, so it fits under a deck
## that is 1 block above its floor.
const BODY_CLEARANCE: float = 0.15


## Moves the body along `motion` (ground px) and `motion_height` (blocks), and stops at the first
## collision. Returns the collision, or null.
func move_and_collide(motion: Vector2, test_only: bool = false, safe_margin: float = 0.08, recovery_as_collision: bool = false, motion_height: float = 0.0) -> KinematicCollision25D:
	var body := core as PhysicsBody3D
	if not body: return null
	if not test_only: _apply_position_write()
	var hit := body.move_and_collide(_motion_3d(motion, motion_height), test_only, safe_margin / TILE_SIZE, recovery_as_collision)
	if not test_only: update_pos()
	return KinematicCollision25D.new(hit, TILE_SIZE) if hit else null


## True if the body would collide when it moves along `motion` from `from`. `from` is a drawn 2D
## transform; the body keeps its current height. `collision` gets the result, if not null.
func test_move(from: Transform2D, motion: Vector2, collision: KinematicCollision25D = null, safe_margin: float = 0.08, recovery_as_collision: bool = false, max_collisions: int = 1, motion_height: float = 0.0) -> bool:
	var body := core as PhysicsBody3D
	if not body: return false
	var xform := Transform3D(body.global_basis, _unproject(from.origin, height))
	var hit := KinematicCollision3D.new()
	var result := body.test_move(xform, _motion_3d(motion, motion_height), hit, safe_margin / TILE_SIZE, recovery_as_collision, max_collisions)
	if collision:
		collision._collision = hit
		collision._tile_size = TILE_SIZE
	return result


func add_collision_exception_with(body: Node) -> void:
	(core as PhysicsBody3D).add_collision_exception_with(_core_of(body))


func remove_collision_exception_with(body: Node) -> void:
	(core as PhysicsBody3D).remove_collision_exception_with(_core_of(body))


## The bodies that this body ignores. 2.5D cores are mapped to their 2.5D nodes.
func get_collision_exceptions() -> Array:
	return (core as PhysicsBody3D).get_collision_exceptions().map(func(b: Node) -> Object: return CollisionObject25D.from_3d(b))


## The gravity at the body, in blocks per second squared (Vector3: 3D Y is up).
func get_gravity() -> Vector3:
	return (core as PhysicsBody3D).get_gravity()


func _motion_3d(motion: Vector2, motion_height: float) -> Vector3:
	return Vector3(motion.x / TILE_SIZE, motion_height, motion.y / TILE_SIZE)


func _core_of(node: Node) -> Node:
	return (node as CollisionObject25D).core if node is CollisionObject25D else node
