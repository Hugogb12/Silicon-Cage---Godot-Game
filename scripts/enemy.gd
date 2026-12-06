extends CharacterBody3D
## IA do inimigo (Tyrant).
##   PATROL -> anda até um ponto de patrulha
##   WAIT   -> para no ponto e olha em volta
##   CHASE  -> viu o jogador: persegue
##   SEARCH -> perdeu de vista: vai ao último lugar onde viu, confere os arredores e volta a patrulhar
##
## Como ele lida com obstáculos (3 camadas):
##   1) NavigationAgent3D  -> rota global pelo navmesh (contorna o que foi baked: paredes, móveis...)
##   2) Sensores (raycast) -> desvio local: afasta o corpo de quinas e paredes enquanto anda
##   3) Anti-travamento    -> se parar de progredir: passo de lado, refaz a rota, recoloca no navmesh
##                            e, em último caso, desiste do objetivo (nunca fica empurrando a parede)

enum State { PATROL, WAIT, CHASE, SEARCH }

# Ângulos (em graus, relativos à direção em que ele anda) dos sensores de desvio
const PROBE_ANGLES := [-90.0, -45.0, 45.0, 90.0]

@export_group("Jumpscare")
@export var kill_distance := 1.6              # distância (m) em que ele pega o jogador
@export var jumpscare_keyword := "jumpscare"  # animação opcional (procura pelo nome, como idle/walk/run)
@export var restart_delay := 1.4              # segundos até reiniciar a cena (0 ou menos = não reinicia)

@export_group("Áudio")
@export var step_sounds: Array[AudioStream]   # arraste 1 ou mais sons de passo aqui
@export var step_interval_walk := 0.55        # segundos entre passos andando
@export var step_interval_run := 0.32         # segundos entre passos correndo

@onready var step_player: AudioStreamPlayer3D = $step_player
var step_timer := 0.0

@export var patrol_destinations: Array[Node3D]

@export_group("Movimento")
@export var patrol_speed := 2.0
@export var chase_speed := 4.0
@export var search_speed := 3.5
@export var acceleration := 14.0
@export var turn_speed := 8.0
@export var path_reach := 0.5     # quão perto (na horizontal) de um ponto do caminho conta como "chegou"
@export var target_reach := 0.8   # idem para o destino final

@export_group("Visão")
@export var view_distance := 15.0
@export var chase_view_distance := 40.0                 # alcance da visão enquanto já está perseguindo
@export_range(30.0, 360.0) var view_angle := 110.0     # cone de visão total, em graus
@export var eye_height := 1.6                           # altura dos olhos acima do chão
@export var close_sense_radius := 2.0                   # percebe o jogador colado nele, até de costas
@export_flags_3d_physics var vision_mask := 0xFFFFFFFF  # o que bloqueia a visão (paredes, portas fechadas...)

@export_group("Perseguição e busca")
@export var lose_sight_delay := 1.0    # segundos sem ver o jogador antes de passar para a busca
@export var repath_interval := 0.2     # de quanto em quanto tempo atualiza o caminho na perseguição
@export var search_points := 3         # pontos extras conferidos ao redor do último local visto
@export var search_radius := 5.0
@export var search_look_time := 2.5    # tempo olhando em volta em cada ponto da busca

@export_group("Desvio de obstáculos")
@export var steering_enabled := true
@export var steering_strength := 0.7     # força com que se afasta de paredes e quinas (0 = desliga, 1+ = forte)
@export var side_clearance := 0.45       # folga lateral que tenta manter das paredes (m)
@export var probe_distance := 1.5        # alcance dos sensores diagonais (m)
@export var probe_height := 0.7          # altura dos sensores acima do chão (m)
@export var body_radius_override := 0.0  # 0 = detecta sozinho pelo CollisionShape3D do inimigo
@export_flags_3d_physics var obstacle_mask := 0xFFFFFFFF  # o que os sensores tratam como obstáculo
@export var steering_ignore_groups: Array[String] = []   # grupos que os sensores ignoram (ex.: "door")

@export_group("Anti-travamento")
@export var stuck_check_interval := 0.7  # de quanto em quanto tempo confere se ele andou o esperado
@export var stuck_min_progress := 0.25   # andou menos que essa fração do esperado = travado
@export var sidestep_time := 0.5         # tempo andando de lado para se soltar de uma quina
@export var ignore_sight_time := 2.5     # não consegue chegar no jogador: procura em vez de empurrar a parede

@export_group("Animação")
# O script procura, entre as animações do AnimationPlayer do modelo, a primeira cujo nome
# CONTÉM a palavra abaixo (sem diferenciar maiúsculas). Ex.: "idle/mixamo_com" contém "idle".
@export var idle_keyword := "idle"     # animação de parado
@export var walk_keyword := "walk"     # animação de andar
@export var run_keyword := "run"       # animação de correr (opcional: se não existir, usa a de andar mais rápida)
@export var anim_blend := 0.25         # segundos de transição suave entre uma animação e outra
@export var walk_anim_speed := 1.5     # velocidade (m/s) em que a animação de andar "casa" com o chão

@export_group("Debug")
@export var debug_navigation := false  # mostra a rota do agente e imprime no Output o que a IA está fazendo

@onready var nav: NavigationAgent3D = $NavigationAgent3D
@onready var player: Node3D = _find_player()
@onready var player_head: Node3D = player.get_node_or_null("head") if player else null

var state := State.WAIT
var destination: Node3D            # ponto de patrulha atual
var destination_value := -1        # índice do ponto atual em patrol_destinations
var recent_destinations: Array[int] = []   # últimos pontos visitados (evita ficar indo e voltando)
var last_known_position := Vector3.ZERO
var last_player_position := Vector3.ZERO
var last_player_velocity := Vector3.ZERO   # para onde o jogador ia quando foi visto pela última vez
var player_visible := false

var state_timer := 0.0
var sight_lost_timer := 0.0
var ignore_sight_timer := 0.0
var repath_timer := 0.0
var look_timer := 0.0
var look_yaw := 0.0
var search_queue: Array[Vector3] = []
var search_looking := false
var calibrated := false
var origin_height := 0.0           # altura da origem do inimigo acima do navmesh (0 se a origem está nos pés)

var body_radius := 0.4             # raio do corpo (lido do CollisionShape3D)
var body_height := 1.8
var floor_cos := 0.7               # normal.y mínimo para uma superfície contar como chão (e não como parede)
var self_rids: Array[RID] = []     # só o próprio inimigo (usado na visão)
var steer_exclude: Array[RID] = [] # ele + jogador (para os sensores de desvio, o jogador não é obstáculo)

var move_dir := Vector3.ZERO       # direção que o caminho pede (antes do desvio)
var progress_timer := 0.0
var progress_origin := Vector3.ZERO
var stuck_count := 0
var stuck_memory := 0.0
var sidestep_timer := 0.0
var sidestep_dir := Vector3.ZERO

var anim: AnimationPlayer          # AnimationPlayer do modelo (achado automaticamente)
var idle_anim := ""
var walk_anim := ""
var run_anim := ""

# Compatível com scripts antigos (ex.: música de perseguição)
var chasing: bool:
	get:
		return state == State.CHASE

var killed = false
var restart_timer := -1.0

func _ready() -> void:
	add_to_group("enemy")  # as portas usam esse grupo para reconhecer o inimigo
	self_rids.append(get_rid())
	steer_exclude.append(get_rid())
	if player is CollisionObject3D:
		steer_exclude.append((player as CollisionObject3D).get_rid())
	var body := _detect_body_size()
	body_radius = body_radius_override if body_radius_override > 0.0 else body.x
	body_height = body.y
	floor_cos = cos(floor_max_angle)
	nav.debug_enabled = debug_navigation
	_diagnose_navigation()
	_enter_wait(0.3)       # dá um instante ao NavigationServer para sincronizar antes do 1º destino
	_setup_animations()


func _physics_process(delta: float) -> void:
	if killed:
		_update_jumpscare(delta)
		return
	if not calibrated and is_on_floor():
		_calibrate_navigation()
	ignore_sight_timer = maxf(ignore_sight_timer - delta, 0.0)
	player_visible = _can_see_player()
	_track_player(delta)
	_update_state(delta)
	_move(delta)
	_update_facing(delta)
	_update_animation()
	_update_footsteps(delta)
	_check_kill()


func _find_player() -> Node3D:
	var scene := get_tree().current_scene
	var found: Node3D = null
	if scene:
		found = scene.get_node_or_null("player") as Node3D
	if found == null:
		found = get_tree().get_first_node_in_group("player") as Node3D
	if found == null:
		push_error("Enemy: não achei o jogador (nó 'player' na raiz da cena ou grupo 'player').")
	return found

## Perseguindo, vendo o jogador e perto o bastante: jumpscare.
func _check_kill() -> void:
	if state != State.CHASE or not player_visible or not is_instance_valid(player):
		return
	var flat := player.global_position - global_position
	flat.y = 0.0
	if flat.length() <= kill_distance:
		_start_jumpscare()


func _start_jumpscare() -> void:
	killed = true
	velocity = Vector3.ZERO
	nav.target_position = global_position   # cancela qualquer rota em andamento
	player.process_mode = Node.PROCESS_MODE_DISABLED
	$jumpscare_cam.make_current()

	if anim:
		anim.speed_scale = 1.0
		var jump_anim := _find_animation(jumpscare_keyword)
		if jump_anim != "":
			anim.get_animation(jump_anim).loop_mode = Animation.LOOP_NONE
			anim.play(jump_anim, anim_blend)
		elif idle_anim != "":
			anim.play(idle_anim, anim_blend)   # sem animação de jumpscare: fica parado
	# opcional: adicione um AudioStreamPlayer chamado "jumpscare_sound" dentro do inimigo
	var sfx := get_node_or_null("jumpscare_sound")
	if sfx and sfx.has_method("play"):
		sfx.play()
	if restart_delay > 0.0:
		await get_tree().create_timer(restart_delay).timeout
		get_tree().reload_current_scene()


## Depois do kill o inimigo fica parado, só virando o rosto para o jogador.
func _update_jumpscare(delta: float) -> void:
	if not is_instance_valid(player):
		return
	var to_player := player.global_position - global_position
	to_player.y = 0.0
	if to_player.length() > 0.1:
		var yaw := atan2(-to_player.x, -to_player.z)
		global_rotation.y = lerp_angle(global_rotation.y, yaw, 1.0 - exp(-turn_speed * 2.0 * delta))
# ------------------------------------------------------------------ API pública

## Escolhe um novo ponto de patrulha que dê para alcançar (evita "dont_choose" e os últimos visitados).
func pick_destination(dont_choose = null) -> void:
	if state == State.CHASE and !killed:
		return
	if patrol_destinations.is_empty():
		_enter_wait(2.0)
		return
	var count := patrol_destinations.size()
	var avoid: int = dont_choose if dont_choose is int else -1
	# candidatos: nem o ponto atual nem os últimos visitados (se houver outros para escolher)
	var candidates: Array[int] = []
	for i in count:
		if i != avoid and not recent_destinations.has(i):
			candidates.append(i)
	if candidates.is_empty():
		for i in count:
			if i != avoid or count == 1:
				candidates.append(i)
	candidates.shuffle()
	for i in candidates:
		var point := patrol_destinations[i]
		if not is_instance_valid(point):
			continue
		if not _set_nav_target(point.global_position):
			continue   # sem caminho até esse ponto agora (bloqueado / fora do navmesh): tenta outro
		destination_value = i
		destination = point
		state = State.PATROL
		stuck_count = 0
		_reset_progress()
		_remember_destination(i)
		return
	_enter_wait(2.0)   # nenhum ponto alcançável agora: espera um pouco e tenta de novo

func stop_enemy() -> void:
	_enter_wait(randf_range(1.0, 10.0))

## Avisa o inimigo de um barulho (tiro, porta batendo, jogador correndo...): ele vai conferir o local.
## Não interrompe uma perseguição em andamento.
func alert(noise_position: Vector3) -> void:
	if state == State.CHASE:
		return
	last_known_position = noise_position
	last_player_velocity = Vector3.ZERO
	_start_search()


func _remember_destination(index: int) -> void:
	recent_destinations.append(index)
	var keep := mini(int((patrol_destinations.size() - 1) * 0.5), 4)
	while recent_destinations.size() > keep:
		recent_destinations.pop_front()


# ------------------------------------------------------------------ Estados

func _update_state(delta: float) -> void:
	match state:
		State.PATROL:
			if player_visible:
				_start_chase()
			elif nav.is_navigation_finished():
				_arrive_at_destination()
		State.WAIT:
			if player_visible:
				_start_chase()
			else:
				_update_look_around(delta)
				state_timer -= delta
				if state_timer <= 0.0:
					pick_destination(destination_value)
		State.CHASE:
			_update_chase(delta)
		State.SEARCH:
			if player_visible:
				_start_chase()
			else:
				_update_search(delta)


func _enter_wait(duration: float) -> void:
	state = State.WAIT
	state_timer = duration
	look_timer = 0.0
	look_yaw = global_rotation.y


func _arrive_at_destination() -> void:
	# cada ponto (destination.gd) pode definir wait_min / wait_max
	var t_min = destination.get("wait_min") if destination else null
	var t_max = destination.get("wait_max") if destination else null
	if t_min == null or t_max == null:
		t_min = 1.0
		t_max = 10.0
	_enter_wait(randf_range(t_min, t_max))


func _start_chase() -> void:
	state = State.CHASE
	sight_lost_timer = 0.0
	repath_timer = repath_interval
	search_looking = false
	stuck_count = 0
	_reset_progress()
	last_known_position = player.global_position
	_set_nav_target(last_known_position)


func _update_chase(delta: float) -> void:
	if player_visible:
		sight_lost_timer = 0.0
		last_known_position = player.global_position
		repath_timer -= delta
		if repath_timer <= 0.0:
			repath_timer = repath_interval
			var goal := _to_navmesh(last_known_position)
			if nav.target_position.distance_to(goal) > 0.3:
				nav.target_position = goal
	else:
		# sem ver o jogador: continua até o último ponto conhecido (não "adivinha" a posição real)
		sight_lost_timer += delta
		if sight_lost_timer >= lose_sight_delay:
			_start_search()


func _start_search() -> void:
	state = State.SEARCH
	search_looking = false
	stuck_count = 0
	_reset_progress()
	search_queue = _build_search_points()
	_search_next()


## Monta a lista de lugares a conferir: onde viu o jogador, um pouco à frente na direção em que ele
## corria e alguns pontos aleatórios por perto. Só entram pontos que dá para alcançar andando
## (nada de ponto "do outro lado da parede" que obrigaria uma volta enorme).
func _build_search_points() -> Array[Vector3]:
	var points: Array[Vector3] = []
	var center := _to_navmesh(last_known_position)
	points.append(center)

	var heading := Vector3(last_player_velocity.x, 0.0, last_player_velocity.z)
	if heading.length() > 0.5:
		var ahead := _to_navmesh(center + heading.normalized() * search_radius * 0.8)
		if _path_length(center, ahead) <= search_radius * 3.0:
			points.append(ahead)

	var attempts := 0
	while points.size() < search_points + 1 and attempts < search_points * 5:
		attempts += 1
		var offset := Vector3(randf_range(-search_radius, search_radius), 0.0, randf_range(-search_radius, search_radius))
		var candidate := _to_navmesh(center + offset)
		if _too_close(candidate, points, search_radius * 0.4):
			continue
		if _path_length(center, candidate) > search_radius * 3.0:
			continue
		points.append(candidate)
	return points


func _search_next() -> void:
	search_looking = false
	_reset_progress()
	if search_queue.is_empty():
		pick_destination(destination_value)   # desistiu: volta a patrulhar
		return
	nav.target_position = search_queue.pop_front()


func _update_search(delta: float) -> void:
	if search_looking:
		_update_look_around(delta)
		state_timer -= delta
		if state_timer <= 0.0:
			_search_next()
	elif nav.is_navigation_finished():
		search_looking = true
		state_timer = search_look_time
		look_timer = 0.0
		look_yaw = global_rotation.y


func _track_player(delta: float) -> void:
	if not is_instance_valid(player) or delta <= 0.0:
		return
	var pos := player.global_position
	if player_visible:
		var v := (pos - last_player_position) / delta
		v.y = 0.0
		if v.length() > 15.0:   # teleporte / troca de cena: ignora
			v = Vector3.ZERO
		last_player_velocity = last_player_velocity.lerp(v, 0.25)
	last_player_position = pos


# ------------------------------------------------------------------ Visão

func _can_see_player() -> bool:
	if not is_instance_valid(player) or ignore_sight_timer > 0.0:
		return false
	var eye := global_position + Vector3.UP * (eye_height - origin_height)
	var to_player := player.global_position - eye
	var distance := to_player.length()
	# perseguindo, ele só desiste ao perder a linha de visão (distância bem maior)
	var max_distance := chase_view_distance if state == State.CHASE else view_distance
	if distance > max_distance:
		return false

	# Cone de visão só vale enquanto ele ainda não está perseguindo.
	# Depois de ver o jogador ele o acompanha em 360° (como quem vira a cabeça).
	if state != State.CHASE and distance > close_sense_radius:
		var forward := -global_transform.basis.z
		forward.y = 0.0
		var flat := Vector3(to_player.x, 0.0, to_player.z)
		if forward.angle_to(flat) > deg_to_rad(view_angle * 0.5):
			return false

	# Linha de visão: paredes e portas fechadas bloqueiam, portas abertas não.
	var space := get_world_3d().direct_space_state
	var targets: Array[Vector3] = [player.global_position]
	if player_head:
		targets.append(player_head.global_position)
	for point in targets:
		var query := PhysicsRayQueryParameters3D.create(eye, point, vision_mask)
		query.exclude = self_rids
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and _is_player_collider(hit.collider):
			return true
	return false


func _is_player_collider(collider: Object) -> bool:
	if collider == player:
		return true
	var node := collider as Node
	return node != null and player.is_ancestor_of(node)


# ------------------------------------------------------------------ Movimento

func _move(delta: float) -> void:
	sidestep_timer = maxf(sidestep_timer - delta, 0.0)
	var target_speed := 0.0
	match state:
		State.PATROL:
			target_speed = patrol_speed
		State.CHASE:
			target_speed = chase_speed
		State.SEARCH:
			target_speed = 0.0 if search_looking else search_speed
	var wants_to_move := target_speed > 0.0 and not nav.is_navigation_finished()
	# direção só no plano horizontal (o Y do caminho não pode roubar velocidade)
	var desired := Vector3.ZERO
	if wants_to_move:
		var to_next := nav.get_next_path_position() - global_position
		to_next.y = 0.0
		if to_next.length() > 0.05:
			move_dir = to_next.normalized()
			desired = _steer(move_dir) * target_speed
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(desired, acceleration * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y += get_gravity().y * delta
	move_and_slide()
	_check_progress(wants_to_move, target_speed, delta)


func _update_facing(delta: float) -> void:
	var yaw := global_rotation.y
	var speed := turn_speed
	var flat_velocity := Vector3(velocity.x, 0.0, velocity.z)
	var to_player := Vector3.ZERO
	if is_instance_valid(player):
		to_player = player.global_position - global_position
		to_player.y = 0.0

	if sidestep_timer > 0.0 and move_dir != Vector3.ZERO:
		yaw = atan2(-move_dir.x, -move_dir.z)   # no passo de lado continua olhando para onde a rota vai
	elif flat_velocity.length() > 0.5:
		yaw = atan2(-flat_velocity.x, -flat_velocity.z)
	elif state == State.CHASE and player_visible and to_player.length() > 0.1:
		yaw = atan2(-to_player.x, -to_player.z)
	elif state == State.WAIT or (state == State.SEARCH and search_looking):
		yaw = look_yaw
		speed *= 0.4   # olhar em volta é mais lento que virar correndo

	global_rotation.y = lerp_angle(global_rotation.y, yaw, 1.0 - exp(-speed * delta))


func _update_look_around(delta: float) -> void:
	look_timer -= delta
	if look_timer <= 0.0:
		look_timer = randf_range(1.0, 2.0)
		look_yaw = global_rotation.y + randf_range(-1.5, 1.5)


# ------------------------------------------------------------------ Desvio de obstáculos

## Corrige a direção pedida pela rota usando sensores (raycasts) à frente e dos lados:
## paredes e quinas próximas "empurram" o corpo para longe, assim ele faz as curvas abertas em vez de
## raspar na quina. Só a parte LATERAL do empurrão é usada: de frente ele não freia (porta que vai
## abrir, destino colado na parede). Obstáculos bem na frente são tratados pelo anti-travamento.
func _steer(dir: Vector3) -> Vector3:
	# passo de lado para se soltar de uma quina (tem prioridade sobre o resto)
	if sidestep_timer > 0.0:
		return (sidestep_dir + dir * 0.35).normalized()
	if not steering_enabled or steering_strength <= 0.0:
		return dir
	var space := get_world_3d().direct_space_state
	var origin := global_position + Vector3.UP * (probe_height - origin_height)
	var push := Vector3.ZERO
	for probe_angle in PROBE_ANGLES:
		var angle: float = probe_angle
		var reach := body_radius + (side_clearance if absf(angle) > 60.0 else probe_distance)
		var probe_dir := dir.rotated(Vector3.UP, deg_to_rad(angle))
		var query := PhysicsRayQueryParameters3D.create(origin, origin + probe_dir * reach, obstacle_mask)
		query.exclude = steer_exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty() or _is_ignored_obstacle(hit.collider):
			continue
		var normal: Vector3 = hit.normal
		if normal.y > floor_cos:
			continue   # rampa / piso caminhável: não é parede
		normal.y = 0.0
		if normal.length_squared() < 0.0001:
			continue
		var closeness := 1.0 - clampf(origin.distance_to(hit.position) / reach, 0.0, 1.0)
		push += normal.normalized() * closeness
	push = push.slide(dir)
	if push.length_squared() < 0.0001:
		return dir
	return (dir + push * steering_strength).normalized()


func _is_ignored_obstacle(collider: Object) -> bool:
	if steering_ignore_groups.is_empty():
		return false
	var node := collider as Node
	for _level in 4:   # o grupo pode estar no nó raiz da porta, não só no corpo de colisão
		if node == null:
			return false
		for group in steering_ignore_groups:
			if node.is_in_group(group):
				return true
		node = node.get_parent()
	return false


func _free_distance(origin: Vector3, dir: Vector3, max_distance: float) -> float:
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * max_distance, obstacle_mask)
	query.exclude = steer_exclude
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return max_distance
	return origin.distance_to(hit.position)


## Anda de lado por um instante, para o lado mais livre, para se soltar de uma quina ou obstáculo.
func _start_sidestep() -> void:
	var forward := move_dir
	if forward == Vector3.ZERO:
		forward = -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()

	var left := forward.rotated(Vector3.UP, deg_to_rad(90.0))
	var origin := global_position + Vector3.UP * (probe_height - origin_height)
	var free_left := _free_distance(origin, left, 2.0)
	var free_right := _free_distance(origin, -left, 2.0)

	if maxf(free_left, free_right) < body_radius + 0.2:
		sidestep_dir = -forward   # encurralado dos dois lados: recua
	else:
		var go_left := free_left > free_right
		if absf(free_left - free_right) < 0.3:
			go_left = stuck_count % 2 == 1   # lados parecidos: alterna a cada tentativa
		sidestep_dir = left if go_left else -left
	sidestep_timer = sidestep_time

# ------------------------------------------------------------------ Anti-travamento

func _reset_progress() -> void:
	progress_timer = 0.0
	progress_origin = global_position


## Quer andar mas quase não sai do lugar? (confere o deslocamento real a cada stuck_check_interval)
func _check_progress(wants_to_move: bool, target_speed: float, delta: float) -> void:
	stuck_memory -= delta
	if stuck_memory <= 0.0:
		stuck_count = 0   # faz tempo que não trava: zera a escalada
	if not wants_to_move:
		_reset_progress()
		return
	progress_timer += delta
	if progress_timer < stuck_check_interval:
		return
	var moved := Vector2(global_position.x - progress_origin.x, global_position.z - progress_origin.z).length()
	var expected := target_speed * progress_timer
	_reset_progress()
	if moved < expected * stuck_min_progress:
		_on_stuck()

## Escalada: 1) passo de lado + refaz a rota  2) volta para o navmesh + outro passo de lado
## 3) desiste do objetivo atual.
func _on_stuck() -> void:
	stuck_count += 1
	stuck_memory = 4.0
	if debug_navigation:
		print("Enemy: travado (", stuck_count, "x) no estado ", State.keys()[state])
	match stuck_count:
		1:
			_start_sidestep()
			_force_repath()
		2:
			_snap_to_navmesh()
			_start_sidestep()
			_force_repath()
		_:
			stuck_count = 0
			_give_up_goal()

func _give_up_goal() -> void:
	match state:
		State.PATROL:
			pick_destination(destination_value)   # outro ponto de patrulha
		State.SEARCH:
			_search_next()                        # próximo ponto da busca
		State.CHASE:
			# Não consegue chegar nele (tem algo no caminho que o navmesh não conhece): em vez de ficar
			# empurrando a parede, vai conferir o último local/arredores e tenta de novo depois.
			ignore_sight_timer = ignore_sight_time
			_start_search()

func _force_repath() -> void:
	var current := nav.target_position
	nav.target_position = current   # reatribuir força o agente a recalcular a rota a partir de onde está

## Se ele ficou enfiado numa quina fora do navmesh, devolve o corpo para dentro (no máximo ~1,5 m).
func _snap_to_navmesh() -> void:
	var map := nav.get_navigation_map()
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return
	var feet := global_position - Vector3.UP * origin_height
	var closest := NavigationServer3D.map_get_closest_point(map, feet)
	var offset := Vector3(closest.x - feet.x, 0.0, closest.z - feet.z)
	if offset.length() > 0.05 and offset.length() < 1.5:
		global_position += offset

# ------------------------------------------------------------------ Animação

func _setup_animations() -> void:
	anim = find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim == null:
		push_warning("Enemy: nenhum AnimationPlayer encontrado dentro do inimigo (o modelo já foi colocado nele?).")
		return
	idle_anim = _find_animation(idle_keyword)
	walk_anim = _find_animation(walk_keyword)
	run_anim = _find_animation(run_keyword)
	print("Enemy: animações disponíveis = ", anim.get_animation_list())
	print("Enemy: idle='", idle_anim, "' | walk='", walk_anim, "' | run='", run_anim, "'")
	if idle_anim == "" or walk_anim == "":
		push_warning("Enemy: não achei a animação de idle e/ou de walk. Veja a lista acima e ajuste 'Idle Keyword' / 'Walk Keyword' no Inspetor.")

	# Animações importadas do Mixamo vêm sem repetição: aqui forçamos o loop
	for anim_name in [idle_anim, walk_anim, run_anim]:
		if anim_name != "":
			anim.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR
	_play_animation(idle_anim)

func _find_animation(keyword: String) -> String:
	if keyword.is_empty():
		return ""
	for anim_name in anim.get_animation_list():
		if anim_name.to_lower().contains(keyword.to_lower()):
			return anim_name
	return ""

@export var step_pitch_walk := 1.0   # junto das variáveis do grupo "Áudio"
@export var step_pitch_run := 1.4

func _update_footsteps(delta: float) -> void:
	var moving := Vector2(velocity.x, velocity.z).length() > 0.5 and is_on_floor()
	if not moving:
		step_timer = 0.0
		if step_player.playing:
			step_player.stop()
		return
	var running := state == State.CHASE
	# Modo 1: um arquivo só com vários passos (o seu caso, "Heavy Metal Footsteps")
	if step_sounds.is_empty():
		if step_player.stream == null:
			return
		step_player.pitch_scale = step_pitch_run if running else step_pitch_walk
		if not step_player.playing:
			step_player.play()
		return
	# Modo 2: vários arquivos, um por passo
	step_timer -= delta
	if step_timer <= 0.0:
		step_timer = step_interval_run if running else step_interval_walk
		step_player.stream = step_sounds.pick_random()
		step_player.pitch_scale = randf_range(0.9, 1.1)
		step_player.play()

func _update_animation() -> void:
	if anim == null:
		return
	var move_speed := Vector2(velocity.x, velocity.z).length()
	var wanted := idle_anim
	var playback_speed := 1.0
	if move_speed > 0.3:
		if state == State.CHASE and run_anim != "":
			wanted = run_anim
		else:
			wanted = walk_anim
			# acelera/desacelera o passo para os pés não "patinarem" no chão
			playback_speed = clampf(move_speed / walk_anim_speed, 0.5, 2.5)
	_play_animation(wanted)
	anim.speed_scale = playback_speed


func _play_animation(anim_name: String) -> void:
	if anim_name == "" or anim.current_animation == anim_name:
		return
	anim.play(anim_name, anim_blend)

# ------------------------------------------------------------------ Navegação

## Ponto do navmesh mais próximo de "pos" (evita alvos "no ar", dentro de móveis ou fora do mapa).
func _to_navmesh(pos: Vector3) -> Vector3:
	var map := nav.get_navigation_map()
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return pos   # o mapa ainda não sincronizou
	return NavigationServer3D.map_get_closest_point(map, pos)


## Aponta o agente para o navmesh mais próximo de "pos". Retorna false se não há caminho até lá.
func _set_nav_target(pos: Vector3) -> bool:
	nav.target_position = _to_navmesh(pos)
	return nav.is_target_reachable()


## Comprimento do caminho andando entre dois pontos do navmesh (INF se não há caminho).
func _path_length(start_pos: Vector3, end_pos: Vector3) -> float:
	var path := NavigationServer3D.map_get_path(nav.get_navigation_map(), start_pos, end_pos, true, nav.navigation_layers)
	if path.size() < 2:
		return 0.0 if start_pos.distance_to(end_pos) < 0.5 else INF
	if path[path.size() - 1].distance_to(end_pos) > 1.0:
		return INF
	var total := 0.0
	for i in range(1, path.size()):
		total += path[i - 1].distance_to(path[i])
	return total


func _too_close(point: Vector3, others: Array[Vector3], min_distance: float) -> bool:
	for other in others:
		if point.distance_to(other) < min_distance:
			return true
	return false


func _calibrate_navigation() -> void:
	# O NavigationAgent3D mede a distância em 3D até pontos que ficam no chão. Se a origem do
	# inimigo está acima do chão (ex.: centro da cápsula), converto o alcance horizontal desejado
	# em distância 3D; senão ele nunca "chega" nos pontos do caminho e fica rodando em volta.
	var map := nav.get_navigation_map()
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return   # o mapa ainda não sincronizou; tenta de novo no próximo frame
	calibrated = true
	var floor_y := NavigationServer3D.map_get_closest_point(map, global_position).y
	origin_height = clampf(global_position.y - floor_y, 0.0, 2.5)
	nav.path_desired_distance = sqrt(path_reach * path_reach + origin_height * origin_height)
	nav.target_desired_distance = sqrt(target_reach * target_reach + origin_height * origin_height)


## Lê raio e altura do CollisionShape3D do inimigo (x = raio, y = altura).
func _detect_body_size() -> Vector2:
	var shapes: Array[Node] = []
	for child in get_children():
		if child is CollisionShape3D:
			shapes.append(child)
	if shapes.is_empty():
		shapes = find_children("*", "CollisionShape3D", true, false)
	for node in shapes:
		var col := node as CollisionShape3D
		if col.shape == null or col.disabled:
			continue
		var col_basis := col.global_transform.basis
		var xz_scale := (col_basis.x.length() + col_basis.z.length()) * 0.5
		var y_scale := col_basis.y.length()
		var shape := col.shape
		if shape is CapsuleShape3D:
			var capsule := shape as CapsuleShape3D
			return Vector2(capsule.radius * xz_scale, capsule.height * y_scale)
		if shape is CylinderShape3D:
			var cylinder := shape as CylinderShape3D
			return Vector2(cylinder.radius * xz_scale, cylinder.height * y_scale)
		if shape is SphereShape3D:
			var sphere := shape as SphereShape3D
			return Vector2(sphere.radius * xz_scale, sphere.radius * 2.0 * y_scale)
		if shape is BoxShape3D:
			var box := shape as BoxShape3D
			return Vector2(minf(box.size.x, box.size.z) * 0.5 * xz_scale, box.size.y * y_scale)
	return Vector2(0.4, 1.8)


## Avisa no Output se o navmesh está mal configurado para o tamanho do inimigo. Essa é a causa nº 1 de
## inimigo que "não entende obstáculos": navmesh baked com raio menor que o do corpo faz a rota passar
## colada nas quinas, e ele raspa e trava.
func _diagnose_navigation() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var regions := scene.find_children("*", "NavigationRegion3D", true, false)
	if regions.is_empty():
		push_warning("Enemy: não há nenhum NavigationRegion3D na cena. Sem navmesh ele não consegue contornar nada.")
		return
	for node in regions:
		var region := node as NavigationRegion3D
		var mesh := region.navigation_mesh
		if mesh == null:
			push_warning("Enemy: '%s' não tem NavigationMesh atribuído." % region.name)
			continue
		if mesh.get_vertices().is_empty():
			push_warning("Enemy: o NavigationMesh de '%s' está vazio. Clique em 'Bake NavMesh' (ignore se você faz o bake em tempo de execução)." % region.name)
			continue
		if mesh.agent_radius < body_radius - 0.01:
			push_warning("Enemy: '%s' foi baked com Agent Radius %.2f, menor que o raio do inimigo (%.2f). Ele vai raspar em quinas e travar. Aumente o Agent Radius do NavigationMesh para pelo menos %.2f e faça o Bake de novo." % [region.name, mesh.agent_radius, body_radius, body_radius])
		if mesh.agent_height < body_height - 0.01:
			push_warning("Enemy: '%s' foi baked com Agent Height %.2f, menor que a altura do inimigo (%.2f). O navmesh inclui lugares baixos demais por onde ele não passa." % [region.name, mesh.agent_height, body_height])
