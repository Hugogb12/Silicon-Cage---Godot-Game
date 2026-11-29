extends Node3D

@export var on = false
@export var on_mat: Material
@export var off_mat: Material
@export var light_bulb: Node3D

@export_group("Áudio")
@export var toggle_sound: AudioStream
@export var sound_volume_db := 0.0
@export var sound_max_distance := 10.0

var sfx: AudioStreamPlayer3D

func _ready():
	sfx = AudioStreamPlayer3D.new()
	sfx.volume_db = sound_volume_db
	sfx.max_distance = sound_max_distance
	add_child(sfx)
	update_light()

func toggle_light():
	on = !on
	if toggle_sound:
		sfx.stream = toggle_sound
		sfx.pitch_scale = randf_range(0.97, 1.03)
		sfx.play()
	update_light()

func update_light():
	if light_bulb == null:
		print("Erro: O nó 'Light Bulb' não foi arrastado para o Inspetor!")
		return
	var diffuser = light_bulb.get_node_or_null("Diffuser")
	var omni_light = light_bulb.get_node_or_null("OmniLight3D")
	var anim_player = $AnimationPlayer
	if on:
		if diffuser:
			diffuser.material_override = on_mat
		if omni_light:
			omni_light.visible = true
		if anim_player:
			anim_player.play("on")
	else:
		if diffuser:
			diffuser.material_override = off_mat
		if omni_light:
			omni_light.visible = false
		if anim_player:
			anim_player.play_backwards("on")
