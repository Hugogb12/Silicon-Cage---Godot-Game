extends Control

@onready var door_bsmt_anim = get_tree().current_scene.get_node("door_bsmt/hinge/AnimationPlayer")
var password = "2097"
var safe_interactable = true

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS 
	$code_door.visible = false
	$settings.visible = false
	$pause_menu.visible = false
	$document_ui.visible = false
	$document_ui2.visible = false
	$credits.visible = false
	print(password)

func open_Settings():
	$pause_menu.visible = false
	$settings.visible = true

func close_Settings():
	$settings.visible = false
	$pause_menu.visible = true

func open_credits():
	$pause_menu.visible = false
	$credits.visible = true

func close_credits():
	$credits.visible = false
	$pause_menu.visible = true


func resume_game():
	get_tree().paused = false
	$pause_menu.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func quit_game():
	get_tree().quit()

func open_document():
	$document_ui.visible = true
	$document_ui2.visible = true
	get_tree().paused = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func close_document():
	$document_ui.visible = false
	$document_ui2.visible = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func open_specific_document(doc_name: String):
	var doc_node = get_node_or_null(doc_name)
	if doc_node:
		doc_node.visible = true
		get_tree().paused = true
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func open_password():
	if safe_interactable: 
		$code_door.visible = true
		get_tree().paused = true
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func confirm_password():
	if $code_door/password.text == password:
		door_bsmt_anim.play("open")
		safe_interactable = false
		exit_safe()

func exit_safe():
	$code_door.visible = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _process(delta: float) -> void:
	if ($document_ui.visible or $document_ui2.visible) and Input.is_action_just_pressed("pause"):
		close_document()
		return
	if $code_door.visible and Input.is_action_just_pressed("pause"):
		exit_safe()
		return
	if Input.is_action_just_pressed("pause") and !$code_door.visible and !$settings.visible:
		$pause_menu.visible = !$pause_menu.visible
		get_tree().paused = $pause_menu.visible
		if get_tree().paused:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		if !get_tree().paused:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
