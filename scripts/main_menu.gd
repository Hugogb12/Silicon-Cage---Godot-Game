extends Control

@export_file("*.tscn") var game_scene: String = "res://levels/level_1.tscn"
@onready var play_button: Button = $Button

func _ready() -> void:
	print("main_menu carregado")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	play_button.pressed.connect(_on_play_pressed)
	play_button.grab_focus()

func _on_play_pressed() -> void:
	print("PLAY clicado, indo para: ", game_scene)
	get_tree().paused = false
	var err := get_tree().change_scene_to_file(game_scene)
	if err != OK:
		push_error("Falhou ao abrir a fase (erro %d): %s" % [err, game_scene])
