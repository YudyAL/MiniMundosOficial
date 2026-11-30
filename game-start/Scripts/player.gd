extends CharacterBody3D


@export var walk_speed := 4.0
@export var run_speed := 8.0
@export var accel := 12.0
@export var turn_speed := 10.0
@export var max_health := 5
@export var attack_cooldown := 0.6
@export var push_distance := 1.5

@export_group("Cámara")
@export var mouse_sens := 0.0025
@export var invertir_y := false
@export var suavizado_camara := 14.0     # más alto = la cámara responde más rápido (menos suave)
@export var vel_teclas_camara := 2.4     # rad/s al girar con las flechas
@export var auto_seguir := true          # la cámara se acomoda sola detrás de Lumi al caminar
@export var espera_auto_seguir := 1.0    # segundos sin tocar la cámara antes de acomodarse
@export var vel_auto_seguir := 2.0
@export var zoom_min := 3.0
@export var zoom_max := 9.0
@export var paso_zoom := 0.6
@export_group("")

const PITCH_MIN := -1.2
const PITCH_MAX := 0.3
const PITCH_DESCANSO := -0.3   # inclinación cómoda (un poco desde arriba)

var health := 5
var is_running := false
var is_attacking := false
var can_attack := true
var invulnerable := false
var knockback := Vector3.ZERO
var controls_locked := false   # true mientras un lanzador estelar mueve a Lumi
var en_nave := false           # true mientras Lumi pilota la Nave Estelar
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

# Cámara: estos son los valores "objetivo"; el SpringArm se acerca a ellos suavemente
var cam_yaw := 0.0
var cam_pitch := PITCH_DESCANSO
var zoom_objetivo := -1.0          # -1 = tomar el largo que deje el nivel
var t_sin_mover_camara := 0.0
var input_mov := Vector2.ZERO

@onready var spring_arm: SpringArm3D = $SpringArm3D
@onready var model: Node3D = $Model
@onready var spin_area: Area3D = $SpinArea
@onready var anim: AnimationPlayer = get_node_or_null("Model/AnimationPlayer")

func _ready() -> void:
	add_to_group("player")
	health = max_health
	Game.reset()
	_setup_inputs()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	cam_yaw = spring_arm.rotation.y
	spring_arm.rotation.x = cam_pitch
	spring_arm.margin = 0.25
	spring_arm.add_excluded_object(get_rid())   # que el brazo no choque con la propia Lumi

func _setup_inputs() -> void:
	var keys := {
		"move_forward": KEY_W, "move_back": KEY_S,
		"move_left": KEY_A, "move_right": KEY_D,
		"run": KEY_SHIFT, "attack": KEY_SPACE,
		"interact": KEY_E, "disparar": KEY_F,
		"camara_izq": KEY_LEFT, "camara_der": KEY_RIGHT,
		"camara_arriba": KEY_UP, "camara_abajo": KEY_DOWN,
		"centrar_camara": KEY_C
	}
	for action in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			var ev := InputEventKey.new()
			ev.physical_keycode = keys[action]
			InputMap.action_add_event(action, ev)

func _unhandled_input(event: InputEvent) -> void:
	var capturado := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and capturado:
		var mm := event as InputEventMouseMotion
		var dy := mm.relative.y * (-1.0 if invertir_y else 1.0)
		cam_yaw = wrapf(cam_yaw - mm.relative.x * mouse_sens, -PI, PI)
		cam_pitch = clampf(cam_pitch - dy * mouse_sens, PITCH_MIN, PITCH_MAX)
		t_sin_mover_camara = 0.0
	elif event is InputEventMouseButton and capturado:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_objetivo = clampf(zoom_objetivo - paso_zoom, zoom_min, zoom_max)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_objetivo = clampf(zoom_objetivo + paso_zoom, zoom_min, zoom_max)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_MIDDLE:
			_centrar_camara()
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# ---------- Cámara ----------

func _process(delta: float) -> void:
	_actualizar_camara(delta)

func _actualizar_camara(delta: float) -> void:
	if zoom_objetivo < 0.0:
		zoom_objetivo = spring_arm.spring_length   # respeta la distancia que fija el nivel

	# Flechas: girar e inclinar sin usar el ratón
	var giro := Input.get_axis("camara_izq", "camara_der")
	var incl := Input.get_axis("camara_abajo", "camara_arriba")
	if giro != 0.0 or incl != 0.0:
		cam_yaw = wrapf(cam_yaw - giro * vel_teclas_camara * delta, -PI, PI)
		cam_pitch = clampf(cam_pitch + incl * vel_teclas_camara * 0.6 * delta, PITCH_MIN, PITCH_MAX)
		t_sin_mover_camara = 0.0
	if Input.is_action_just_pressed("centrar_camara"):
		_centrar_camara()

	# Seguimiento automático: si no tocas la cámara un momento, se acomoda
	# detrás de Lumi mientras camina (no gira si caminas hacia la cámara).
	t_sin_mover_camara += delta
	if auto_seguir and not controls_locked and not is_attacking and t_sin_mover_camara > espera_auto_seguir:
		var plano := Vector2(velocity.x, velocity.z)
		var adelante := -input_mov.y   # 1 = hacia adelante, -1 = hacia la cámara
		if plano.length() > 1.0 and adelante > -0.3:
			var yaw_detras := atan2(-velocity.x, -velocity.z)
			var peso := clampf(0.35 + adelante, 0.35, 1.0)
			cam_yaw = wrapf(lerp_angle(cam_yaw, yaw_detras, minf(vel_auto_seguir * peso * delta, 1.0)), -PI, PI)
			cam_pitch = lerpf(cam_pitch, PITCH_DESCANSO, minf(0.8 * delta, 1.0))

	# Suavizado: el brazo se acerca al objetivo sin saltos
	var k := 1.0 - exp(-suavizado_camara * delta)
	spring_arm.rotation.y = lerp_angle(spring_arm.rotation.y, cam_yaw, k)
	spring_arm.rotation.x = lerpf(spring_arm.rotation.x, cam_pitch, k)
	spring_arm.spring_length = lerpf(spring_arm.spring_length, zoom_objetivo, 1.0 - exp(-8.0 * delta))

# Pone la cámara detrás de hacia donde mira Lumi (tecla C o clic central).
func _centrar_camara() -> void:
	cam_yaw = wrapf(model.rotation.y + PI, -PI, PI)
	cam_pitch = PITCH_DESCANSO
	t_sin_mover_camara = 0.0

# ---------- Movimiento ----------

func _physics_process(delta: float) -> void:
	if controls_locked:
		input_mov = Vector2.ZERO
		return
	if not is_on_floor():
		velocity.y -= gravity * delta

	var move_input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	input_mov = move_input
	var yaw := Basis(Vector3.UP, spring_arm.rotation.y)
	var dir := (yaw * Vector3(move_input.x, 0.0, move_input.y)).normalized()
	
	is_running = (Input.is_action_pressed("run") or Input.is_physical_key_pressed(KEY_SHIFT)) and dir != Vector3.ZERO
	var speed := run_speed if is_running else walk_speed
	var target := dir * speed

	velocity.x = move_toward(velocity.x, target.x, accel * delta * speed) + knockback.x
	velocity.z = move_toward(velocity.z, target.z, accel * delta * speed) + knockback.z
	knockback = knockback.lerp(Vector3.ZERO, 10.0 * delta)

	if dir != Vector3.ZERO and not is_attacking:
		model.rotation.y = lerp_angle(model.rotation.y, atan2(dir.x, dir.z), turn_speed * delta)

	move_and_slide()

	if Input.is_action_just_pressed("attack") and can_attack:
		_spin_attack()

	if not is_attacking:
		if dir == Vector3.ZERO:
			_play("idle")
		elif is_running:
			_play("run")
		else:
			_play("walk")

func _spin_attack() -> void:
	can_attack = false
	is_attacking = true
	_play("attack")
	# Giro visual de 360°
	var tween := create_tween()
	tween.tween_property(model, "rotation:y", model.rotation.y + TAU, 0.3)
	tween.finished.connect(func(): is_attacking = false)
	# Afecta a todo lo que esté alrededor
	for body in spin_area.get_overlapping_bodies():
		if body.has_method("on_spin"):
			body.on_spin(global_position, push_distance)
	# También activa áreas (por ejemplo, los lanzadores estelares)
	for area in spin_area.get_overlapping_areas():
		if area.has_method("on_spin"):
			area.on_spin(global_position, push_distance)
	await get_tree().create_timer(attack_cooldown).timeout
	can_attack = true

func take_damage(amount: int, from_pos: Vector3) -> void:
	if invulnerable:
		return
	health -= amount
	var away := (global_position - from_pos)
	away.y = 0.0
	knockback = away.normalized() * 6.0
	invulnerable = true
	Game.jugador_herido.emit()
	_parpadeo()
	if health <= 0:
		Game.lose()
		return
	await get_tree().create_timer(1.0).timeout
	invulnerable = false

func _parpadeo() -> void:
	# Lumi parpadea mientras es invulnerable
	if en_nave:
		return   # va escondida dentro de la nave: la nave hace su propio efecto
	var tw := create_tween()
	for i in 5:
		tw.tween_callback(func(): model.visible = false)
		tw.tween_interval(0.09)
		tw.tween_callback(func(): model.visible = not en_nave)
		tw.tween_interval(0.09)

func _play(anim_name: String) -> void:
	if anim == null:
		return
	if anim_name == "walk" and not anim.has_animation("walk"):
		anim_name = "run"
	if anim.has_animation(anim_name) and anim.current_animation != anim_name:
		anim.play(anim_name)
