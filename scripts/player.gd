class_name Player
extends CharacterBody2D
## Movement only. The level script owns flipping, crushing and respawning.
##
## Controls: SPACE/W/UP = jump (hold for height), D = speed up, A = slow down.
##
## Defaults are tuned for this project's 16px tiles and a 32x32 character.

signal died(cause: String)
## Emitted once per body the player collided with this physics frame.
## level.gd uses this to notice spikes, since the death bodies are StaticBody2D.
signal body_touched(collider: Object)

@export_group("Speed")
@export var base_speed: float = 200.0
@export var fast_multiplier: float = 1.25
@export var slow_multiplier: float = 0.75
## Off = free left/right control instead of auto-run. Handy while tuning jumps.
@export var auto_run: bool = true

@export_group("Jump")
@export var gravity: float = 1750.0
@export var jump_velocity: float = -520.0
## Gravity is multiplied by this while falling, so the arc feels snappy.
@export var fall_multiplier: float = 1.30
## Releasing jump early clamps upward speed to this -- variable jump height.
@export var jump_cut_velocity: float = -200.0
@export var max_fall_speed: float = 900.0

@export_group("Forgiveness")
## Grace period to still jump just after walking off a ledge.
@export var coyote_time: float = 0.10
## Pressing jump this early before landing still registers.
@export var jump_buffer_time: float = 0.12

@export_group("Feedback")
@export var crush_warning_color: Color = Color(1.0, 0.35, 0.35)

var alive: bool = true
var frozen: bool = false

@onready var shape_node: CollisionShape2D = $CollisionShape2D

var _white_sprite: AnimatedSprite2D
var _black_sprite: AnimatedSprite2D
var _coyote: float = 0.0
var _buffer: float = 0.0


func _ready() -> void:
	InputSetup.ensure()
	_white_sprite = get_node_or_null(^"WhiteArt/AnimatedSprite2D") as AnimatedSprite2D
	_black_sprite = get_node_or_null(^"BlackArt/AnimatedSprite2D") as AnimatedSprite2D
	set_world_is_black(true)
	_play(&"run")


## Black world = black background, so the WHITE stickman is the visible one.
func set_world_is_black(is_black: bool) -> void:
	var white_art := get_node_or_null(^"WhiteArt")
	var black_art := get_node_or_null(^"BlackArt")
	if white_art:
		white_art.visible = is_black
	if black_art:
		black_art.visible = not is_black


func _physics_process(delta: float) -> void:
	if not alive or frozen:
		return
	_tick_timers(delta)
	_apply_gravity(delta)
	_handle_jump()
	velocity.x = _horizontal_speed()
	move_and_slide()
	_report_collisions()
	_update_animation()


func _tick_timers(delta: float) -> void:
	if is_on_floor():
		_coyote = coyote_time
	else:
		_coyote = maxf(_coyote - delta, 0.0)

	if Input.is_action_just_pressed(&"jump"):
		_buffer = jump_buffer_time
	else:
		_buffer = maxf(_buffer - delta, 0.0)


func _apply_gravity(delta: float) -> void:
	var g := gravity
	if velocity.y > 0.0:
		g *= fall_multiplier
	velocity.y = minf(velocity.y + g * delta, max_fall_speed)


func _handle_jump() -> void:
	if _buffer > 0.0 and _coyote > 0.0:
		velocity.y = jump_velocity
		_buffer = 0.0
		_coyote = 0.0
	if Input.is_action_just_released(&"jump") and velocity.y < jump_cut_velocity:
		velocity.y = jump_cut_velocity


func _horizontal_speed() -> float:
	var fast := Input.is_action_pressed(&"move_right")
	var slow := Input.is_action_pressed(&"move_left")

	if not auto_run:
		return (float(fast) - float(slow)) * base_speed

	var mult := 1.0
	if fast and not slow:
		mult = fast_multiplier
	elif slow and not fast:
		mult = slow_multiplier
	return base_speed * mult


func _report_collisions() -> void:
	for i in get_slide_collision_count():
		body_touched.emit(get_slide_collision(i).get_collider())


func _update_animation() -> void:
	if not is_on_floor():
		_play(&"idle")          # no jump animation yet; idle reads fine mid-air
	elif absf(velocity.x) > 1.0:
		_play(&"run")
	else:
		_play(&"idle")


func _play(anim: StringName) -> void:
	for s in [_white_sprite, _black_sprite]:
		if s == null or s.sprite_frames == null:
			continue
		if s.sprite_frames.has_animation(anim) and s.animation != anim:
			s.play(anim)


## Tints the character while flipping right now would crush them.
func set_crush_warning(danger: bool) -> void:
	var c := crush_warning_color if danger else Color.WHITE
	for s in [_white_sprite, _black_sprite]:
		if s:
			s.modulate = c


func kill(cause: String) -> void:
	if not alive:
		return
	alive = false
	velocity = Vector2.ZERO
	set_crush_warning(false)
	_play(&"death")
	died.emit(cause)


func respawn_at(pos: Vector2) -> void:
	global_position = pos
	velocity = Vector2.ZERO
	_coyote = 0.0
	_buffer = 0.0
	alive = true
	set_crush_warning(false)
	_play(&"run")
