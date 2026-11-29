extends Control

@export var reload_on_finish := false   # true = recarrega a fase (morte) | false = fecha o jogo (final)
@export var duration := 8.0             # segundos até fechar/recarregar

func _ready() -> void:
	$AnimationPlayer.play("fade")
	await get_tree().create_timer(duration, true).timeout
	if reload_on_finish:
		get_tree().reload_current_scene()
	else:
		get_tree().quit()
