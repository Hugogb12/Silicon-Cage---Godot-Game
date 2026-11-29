extends CanvasLayer

var player_head

func _ready() -> void:
	if get_tree().current_scene.name == "level":
		player_head = get_tree().current_scene.get_node("player/head")

func set_master_volume(value):
	AudioServer.set_bus_volume_db(0, linear_to_db(value))

func set_look_speed(value):
	if player_head != null:
		player_head.sensitivity = value

func set_window_mode(index):
	if index == 0:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif index == 1:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
