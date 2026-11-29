extends Node3D

@export var door_collision: CollisionShape3D
@export var close_delay := 1.0
@export var close_pitch := 1.5
@export_group("Áudio")
@export var open_sound: AudioStream
@export var close_sound: AudioStream
@export var sound_volume_db := 0.0
@export var sound_max_distance := 15.0

var opened := false
var player_opened := false
var enemies_inside := 0
var sfx: AudioStreamPlayer3D
@onready var door_body: PhysicsBody3D = _find_door_body()

func _ready() -> void:
	sfx = AudioStreamPlayer3D.new()
	sfx.volume_db = sound_volume_db
	sfx.max_distance = sound_max_distance
	add_child(sfx)
	await get_tree().process_frame
	for enemy in get_tree().get_nodes_in_group("enemy"):
		_ignore_enemy(enemy)

func _find_door_body() -> PhysicsBody3D:
	var node: Node = door_collision
	while node != null and not node is PhysicsBody3D:
		node = node.get_parent()
	return node as PhysicsBody3D

func _is_enemy(body: Node) -> bool:
	return body.is_in_group("enemy") or body.name == "enemy"

func _ignore_enemy(body: Node) -> void:
	var enemy := body as PhysicsBody3D
	if enemy and door_body:
		enemy.add_collision_exception_with(door_body)

func ai_enable_door(body: Node3D) -> void:
	if not _is_enemy(body):
		return
	enemies_inside += 1
	_ignore_enemy(body)
	update_door()

func ai_disable_door(body: Node3D) -> void:
	if not _is_enemy(body):
		return
	enemies_inside = maxi(enemies_inside - 1, 0)
	await get_tree().create_timer(close_delay, false).timeout
	update_door()

func toggleDoor() -> void:
	player_opened = not opened
	update_door()

func update_door() -> void:
	var should_open := player_opened or enemies_inside > 0
	if should_open == opened:
		return
	opened = should_open
	if opened:
		_play_sound(open_sound)
		$AnimationPlayer.play("open")
	else:
		_play_sound(close_sound, close_pitch)
		$AnimationPlayer.play_backwards("open")

func _play_sound(stream: AudioStream, pitch: float = 1.0) -> void:
	if stream == null:
		return
	sfx.stream = stream
	sfx.pitch_scale = pitch * randf_range(0.95, 1.05)
	sfx.play()
