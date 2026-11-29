extends Area3D

@export var scene_name: String = "ending"
@export var debug := true   # imprime diagnóstico no console (aba Output); desligue quando funcionar

var triggered := false
var _player: CollisionObject3D
var _scene_path := ""
var _debug_timer := 0.0


func _ready() -> void:
	# Conecta o sinal por código (não duplica se já estiver conectado no editor)
	if not body_entered.is_connected(enter_trigger):
		body_entered.connect(enter_trigger)
	_player = get_tree().current_scene.get_node_or_null("player") as CollisionObject3D
	_scene_path = _resolve_scene_path()
	_check_setup()


# ------------------------------------------------------------------ Disparo

func enter_trigger(body: Node3D) -> void:
	if debug:
		print("[GATILHO] entrou: ", body.name)
	if triggered or body.name != "player":
		return
	if not ResourceLoader.exists(_scene_path):
		push_error("[GATILHO] Cena não encontrada: " + _scene_path)
		return
	triggered = true
	if debug:
		print("[GATILHO] indo para ", _scene_path)
	# deferido: não se troca de cena no meio do processamento de física
	get_tree().change_scene_to_file.call_deferred(_scene_path)


func _physics_process(delta: float) -> void:
	if triggered or _player == null:
		return

	# Plano B: se o jogador está dentro de um shape do gatilho, dispara mesmo que o
	# sinal do Godot não tenha chegado (layer/máscara, por exemplo).
	if _player_inside_shapes():
		if debug:
			print("[GATILHO] detecção manual: jogador dentro do shape (o sinal do Godot não chegou)")
		enter_trigger(_player)
		return

	if not debug:
		return
	_debug_timer -= delta
	if _debug_timer > 0.0:
		return
	_debug_timer = 0.5
	var distance := global_position.distance_to(_player.global_position)
	if distance < 8.0:
		print("[GATILHO] jogador a ", snappedf(distance, 0.1), " m da origem do gatilho")
		for child in get_children():
			var cs := child as CollisionShape3D
			if cs and cs.shape != null:
				var center := cs.global_transform * cs.shape.get_debug_mesh().get_aabb().get_center()
				print("[GATILHO]   shape '", cs.name, "': ", _shape_info(cs),
					" | jogador - centro do shape = ", (_player.global_position - center).snappedf(0.1))


# ------------------------------------------------------------------ Verificação inicial

func _check_setup() -> void:
	if not ResourceLoader.exists(_scene_path):
		push_error("[GATILHO] Cena não encontrada: " + _scene_path)
	elif debug:
		print("[GATILHO] cena do final: ", _scene_path)

	var shape_count := 0
	for child in get_children():
		var cs := child as CollisionShape3D
		if cs == null:
			continue
		if cs.shape == null or cs.disabled:
			push_error("[GATILHO] '" + cs.name + "' está sem shape ou desativado.")
		else:
			shape_count += 1
			if debug:
				print("[GATILHO] shape '", cs.name, "': ", _shape_info(cs))
	if shape_count == 0:
		push_error("[GATILHO] Nenhum CollisionShape3D válido: o gatilho nunca vai disparar.")

	if _player == null:
		push_error("[GATILHO] Nó 'player' não encontrado na raiz da cena atual.")
		return

	if debug:
		print("[GATILHO] origem em ", global_position, " | monitoring=", monitoring,
			" | layer=", collision_layer, " | mask=", collision_mask)
		print("[GATILHO] player em ", _player.global_position, " | layer=", _player.collision_layer)

	# Se a máscara do gatilho não enxerga a layer do jogador, o sinal nunca dispara.
	if (collision_mask & _player.collision_layer) == 0:
		push_warning("[GATILHO] A máscara do gatilho não inclui a layer do jogador; corrigindo automaticamente.")
		collision_mask |= _player.collision_layer


func _shape_info(cs: CollisionShape3D) -> String:
	var aabb := cs.shape.get_debug_mesh().get_aabb()
	var sc := cs.global_transform.basis.get_scale()
	return "%s | tamanho no mundo=%s | centro no mundo=%s" % [
		cs.shape.get_class(), aabb.size * sc, cs.global_transform * aabb.get_center()]


# ------------------------------------------------------------------ Detecção manual

func _player_inside_shapes() -> bool:
	# testa o corpo do jogador em alguns pontos (a origem pode estar nos pés ou no centro)
	for child in get_children():
		var cs := child as CollisionShape3D
		if cs == null or cs.shape == null or cs.disabled:
			continue
		for y in [-0.6, 0.0, 0.6]:
			if _point_in_shape(cs, _player.global_position + Vector3.UP * y):
				return true
	return false


func _point_in_shape(cs: CollisionShape3D, point: Vector3) -> bool:
	var local := cs.global_transform.affine_inverse() * point
	var box := cs.shape as BoxShape3D
	if box:
		var half := box.size * 0.5
		return absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z
	var sphere := cs.shape as SphereShape3D
	if sphere:
		return local.length() <= sphere.radius
	return cs.shape.get_debug_mesh().get_aabb().has_point(local)


# ------------------------------------------------------------------ Caminho da cena

func _resolve_scene_path() -> String:
	if scene_name.begins_with("res://"):
		return scene_name
	var file := scene_name if scene_name.ends_with(".tscn") else scene_name + ".tscn"
	var path := "res://scenery/" + file
	if ResourceLoader.exists(path):
		return path
	# não está em res://scenery/: procura o arquivo no projeto (só funciona rodando pelo editor)
	var found := _find_file("res://", file)
	return found if found != "" else path


func _find_file(dir_path: String, file_name: String) -> String:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return ""
	if dir.file_exists(file_name):
		return dir_path.path_join(file_name)
	for sub in dir.get_directories():
		if sub.begins_with("."):
			continue
		var found := _find_file(dir_path.path_join(sub), file_name)
		if found != "":
			return found
	return ""
