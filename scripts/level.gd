extends Node2D
## Owns the world flip, crush detection, hazards and respawning.
## Attach this to the root node of a level scene (the "Test" node).
##
## How the flip works: BOTH solid bodies stay in the physics world at all times.
## Only the player's collision_mask changes. That is what makes the crush check
## possible -- the inactive world is still there to be queried.

signal level_complete()
signal player_died(cause: String)

## Typed against the script itself rather than a class_name, so this file
## parses even before the editor has rebuilt its global class cache.
const PlayerScript := preload("res://scripts/player.gd")

@export_group("Flip")
@export var flip_cooldown: float = 1.0
## The crush probe is shrunk by this much on each side, so grazing a tile corner
## by a pixel is not a death. Raise it if crushes start feeling unfair.
@export var crush_shrink: Vector2 = Vector2(1, 1)
## Tint the player red whenever flipping would kill them.
@export var show_crush_warning: bool = true

@export_group("Rules")
## Seconds the death animation plays before respawning.
@export var death_delay: float = 0.45
## Falling past this Y counts as a death.
@export var void_y: float = 1200.0
## The exit is a bare CollisionShape2D, so completion is a proximity check.
@export var exit_radius: float = 16.0

@export_group("Nodes")
@export var player_path: NodePath = ^"Player"
@export var black_map_path: NodePath = ^"blackMap"
@export var white_map_path: NodePath = ^"whiteMap"
@export var black_solid_path: NodePath = ^"blackHitboxes"
@export var white_solid_path: NodePath = ^"whiteHitboxes"
@export var black_death_path: NodePath = ^"blackDeath"
@export var white_death_path: NodePath = ^"whiteDeath"
@export var spawn_path: NodePath = ^"spawn"
@export var exit_path: NodePath = ^"exit"

const LAYER_PLAYER := 1
const LAYER_BLACK_SOLID := 2
const LAYER_WHITE_SOLID := 3
const LAYER_BLACK_DEATH := 4
const LAYER_WHITE_DEATH := 5

var black_active: bool = true

var _player: PlayerScript
var _black_map: CanvasItem
var _white_map: CanvasItem
var _black_solid: PhysicsBody2D
var _white_solid: PhysicsBody2D
var _black_death: PhysicsBody2D
var _white_death: PhysicsBody2D
var _spawn: Node2D
var _exit: Node2D
var _crush_shape: Shape2D
var _cooldown: float = 0.0
var _resolving_death: bool = false


func _ready() -> void:
	InputSetup.ensure()

	_player      = get_node_or_null(player_path) as PlayerScript
	_black_map   = get_node_or_null(black_map_path) as CanvasItem
	_white_map   = get_node_or_null(white_map_path) as CanvasItem
	_black_solid = get_node_or_null(black_solid_path) as PhysicsBody2D
	_white_solid = get_node_or_null(white_solid_path) as PhysicsBody2D
	_black_death = get_node_or_null(black_death_path) as PhysicsBody2D
	_white_death = get_node_or_null(white_death_path) as PhysicsBody2D
	_spawn       = get_node_or_null(spawn_path) as Node2D
	_exit        = get_node_or_null(exit_path) as Node2D

	if _player == null:
		push_error("level.gd: no Player at '%s'. Instance Player.tscn into the level." % player_path)
		return
	if _black_solid == null or _white_solid == null:
		push_warning("level.gd: missing blackHitboxes/whiteHitboxes -- crush detection is off.")

	_setup_layers()
	_build_crush_shape()

	_player.died.connect(_on_player_died)
	_player.body_touched.connect(_on_body_touched)

	set_world(true)
	respawn()


func _process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown = maxf(_cooldown - delta, 0.0)
	if _player == null or not _player.alive:
		return
	if _player.global_position.y > void_y:
		kill("FELL")
		return
	if _exit and _player.global_position.distance_to(_exit.global_position) < exit_radius:
		_reach_exit()
		return
	if show_crush_warning:
		_player.set_crush_warning(would_crush(not black_active))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"flip"):
		try_flip()
	elif event.is_action_pressed(&"restart"):
		respawn()


# --- flipping -----------------------------------------------------------

func try_flip() -> void:
	if _player == null or not _player.alive:
		return
	if _cooldown > 0.0:
		return
	_cooldown = flip_cooldown
	if would_crush(not black_active):
		kill("CRUSHED")
	else:
		set_world(not black_active)


func set_world(is_black: bool) -> void:
	black_active = is_black
	if _black_map:
		_black_map.visible = is_black
	if _white_map:
		_white_map.visible = not is_black
	if _player == null:
		return
	# Collide only with the active world's solids and its hazards.
	var solid := _bit(LAYER_BLACK_SOLID if is_black else LAYER_WHITE_SOLID)
	var death := _bit(LAYER_BLACK_DEATH if is_black else LAYER_WHITE_DEATH)
	_player.collision_mask = solid | death
	_player.set_world_is_black(is_black)


## Would switching to the target world leave the player inside solid geometry?
## Always ask BEFORE swapping -- reacting to a collision afterwards is
## unreliable, because move_and_slide will already have ejected the player.
func would_crush(target_is_black: bool) -> bool:
	var target := _black_solid if target_is_black else _white_solid
	if target == null or _crush_shape == null or _player == null:
		return false

	var q := PhysicsShapeQueryParameters2D.new()
	q.shape = _crush_shape
	q.transform = _player.shape_node.global_transform
	q.collide_with_bodies = true
	q.collide_with_areas = false
	q.collision_mask = _bit(LAYER_BLACK_SOLID if target_is_black else LAYER_WHITE_SOLID)
	var ignore: Array[RID] = [_player.get_rid()]
	q.exclude = ignore
	return not get_world_2d().direct_space_state.intersect_shape(q, 1).is_empty()


# --- hazards, exit, death -----------------------------------------------

func _on_body_touched(collider: Object) -> void:
	if collider == null:
		return
	if collider == _black_death and black_active:
		kill("SPIKES")
	elif collider == _white_death and not black_active:
		kill("SPIKES")


func _reach_exit() -> void:
	if _resolving_death:
		return
	print("LEVEL COMPLETE")
	level_complete.emit()
	call_deferred("respawn")


func kill(cause: String) -> void:
	if _resolving_death or _player == null or not _player.alive:
		return
	_resolving_death = true
	_player.kill(cause)
	await get_tree().create_timer(death_delay).timeout
	respawn()


func respawn() -> void:
	_resolving_death = false
	_cooldown = 0.0
	set_world(true)
	if _player == null:
		return
	_player.respawn_at(_spawn.global_position if _spawn else _player.global_position)


func _on_player_died(cause: String) -> void:
	print("DIED: ", cause)
	player_died.emit(cause)


# --- wiring -------------------------------------------------------------

func _setup_layers() -> void:
	_player.collision_layer = _bit(LAYER_PLAYER)
	_put_on_layer(_black_solid, LAYER_BLACK_SOLID)
	_put_on_layer(_white_solid, LAYER_WHITE_SOLID)
	_put_on_layer(_black_death, LAYER_BLACK_DEATH)
	_put_on_layer(_white_death, LAYER_WHITE_DEATH)


func _put_on_layer(body: PhysicsBody2D, layer: int) -> void:
	if body == null:
		return
	body.collision_layer = _bit(layer)
	body.collision_mask = 0


func _build_crush_shape() -> void:
	var s: Shape2D = _player.shape_node.shape
	if s is RectangleShape2D:
		var shrunk := RectangleShape2D.new()
		shrunk.size = (s as RectangleShape2D).size - crush_shrink * 2.0
		_crush_shape = shrunk
	else:
		_crush_shape = s


static func _bit(layer: int) -> int:
	return 1 << (layer - 1)
