extends CharacterBody3D

const SPEED = 5.0
const JUMP_VELOCITY = 4.5

var is_on_ladder := false

func _physics_process(delta: float) -> void:
	if is_on_ladder:
		var climb := Input.get_axis("forward", "backward")
		velocity.y = -climb * SPEED
	else:
		if not is_on_floor():
			velocity += get_gravity() * delta

	if Input.is_action_just_pressed("jump") and (is_on_floor() or is_on_ladder):
		is_on_ladder = false
		velocity.y = JUMP_VELOCITY

	var input_dir := Input.get_vector("left", "right", "forward", "backward")
	var direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if direction:
		velocity.x = direction.x * SPEED
		velocity.z = direction.z * SPEED
	else:
		velocity.x = move_toward(velocity.x, 0, SPEED)
		velocity.z = move_toward(velocity.z, 0, SPEED)

	move_and_slide()

	is_on_ladder = false
	for i in range(get_slide_collision_count()):
		var collision = get_slide_collision(i)
		var collider = collision.get_collider()
		if collider and collider.is_in_group("ladder"):
			is_on_ladder = true
			break
