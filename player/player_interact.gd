extends RayCast3D

@onready var crosshair = get_parent().get_parent().get_node("player_ui/CanvasLayer/crosshair")
@onready var player_ui = get_parent().get_parent().get_node("player_ui")

func _physics_process(delta: float) -> void:
	if is_colliding():
		var hit = get_collider()
		if hit.name == "light_sw":
			if !crosshair.visible:
				crosshair.visible = true
			if Input.is_action_just_pressed("interact"):
				hit.get_parent().toggle_light()
		if hit:
			if hit.get("target_document_name") != null:
					if !crosshair.visible:
						crosshair.visible = true
					if Input.is_action_just_pressed("interact"):
						player_ui.open_specific_document(hit.target_document_name)
						crosshair.visible = false
			if hit.name == "bsmt_door":
				if !crosshair.visible:
					crosshair.visible = true
				if Input.is_action_just_pressed("interact"):
					player_ui.open_password()
			if hit.name == "door":
				if !crosshair.visible:
					crosshair.visible = true
				if Input.is_action_just_pressed("interact"):
					hit.get_parent().toggleDoor()
			if hit.name == "drawer":
				if !crosshair.visible:
					crosshair.visible = true
				if Input.is_action_just_pressed("interact"):
					hit.get_parent().toggleDoor()
		else:
			if crosshair.visible:
				crosshair.visible = false
	else:
		if crosshair.visible:
			crosshair.visible = false
