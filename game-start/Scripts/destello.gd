extends CharacterBody3D
# Destello: cristal estelar agitado. Gira cerca de él (ESPACIO) para calmarlo.
# Escena: CharacterBody3D (este script) + CollisionShape3D. El brillo se arma por código.

const Formas = preload("res://Scripts/formas.gd")
# Colores cálidos/saturados: el mapa ya tiene mucho azul y violeta, así se distinguen mejor
const COLORES := [
	Color(1.0, 0.85, 0.2), Color(1.0, 0.55, 0.15), Color(1.0, 0.4, 0.75),
	Color(0.55, 1.0, 0.35),
]
const ALTO_HAZ := 7.0

# Haz de luz vertical que se ve desde lejos (se desvanece hacia arriba)
const SHADER_HAZ := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 color : source_color = vec4(1.0);
uniform float alto = 7.0;
uniform float intensidad = 1.0;
varying float h;
void vertex() {
	h = VERTEX.y / alto + 0.5;
}
void fragment() {
	float fade = pow(1.0 - clamp(h, 0.0, 1.0), 1.6);
	float borde = pow(abs(dot(NORMAL, VIEW)), 1.5);
	ALBEDO = color.rgb * intensidad;
	ALPHA = fade * borde * 0.8;
}
"""

@export var walk_detect := 4.0   # detecta a Lumi a 4 m si camina
@export var run_detect := 8.0    # y a 8 m si corre
@export var speed := 3.0
@export var flee_from_player := false   # true = huye en vez de perseguir

var calmed := false
var player: Node3D
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var color := Color(1.0, 0.85, 0.2)
var visual: Node3D
var cristal: MeshInstance3D
var luz: OmniLight3D
var halo: MeshInstance3D
var haz: MeshInstance3D
var mat_haz: ShaderMaterial
var t := 0.0


func _ready() -> void:
	add_to_group("destello")
	collision_mask |= 2   # no se cae de las islas
	player = get_tree().get_first_node_in_group("player")
	color = COLORES[randi() % COLORES.size()]
	t = randf() * 10.0
	_construir()


func _construir() -> void:
	visual = Node3D.new()
	visual.position.y = 0.45
	add_child(visual)

	# Cristal más grande y con más emisión
	var mat_cristal := Formas.mat(color, 4.5, 0.4, 0.25)
	mat_cristal.cull_mode = BaseMaterial3D.CULL_DISABLED
	cristal = Formas.malla(Formas.estrella_mesh(4, 0.46, 0.17, 0.16), mat_cristal)
	cristal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.add_child(cristal)
	var nucleo := Formas.esfera(0.14, Formas.mat(Color(1, 1, 1), 6.0, 0.0), Vector3.ZERO, 12)
	nucleo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.add_child(nucleo)

	# Halo que siempre mira a la cámara y late
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	grad.add_point(0.35, Color(1, 1, 1, 0.45))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	var mat_halo := StandardMaterial3D.new()
	mat_halo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_halo.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat_halo.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat_halo.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat_halo.billboard_keep_scale = true
	mat_halo.albedo_texture = tex
	mat_halo.albedo_color = color
	var quad := QuadMesh.new()
	quad.size = Vector2(1.8, 1.8)
	halo = Formas.malla(quad, mat_halo)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.add_child(halo)

	# Haz de luz hacia el cielo: se ve por encima de árboles y muros
	var shader := Shader.new()
	shader.code = SHADER_HAZ
	mat_haz = ShaderMaterial.new()
	mat_haz.shader = shader
	mat_haz.set_shader_parameter("color", color)
	mat_haz.set_shader_parameter("alto", ALTO_HAZ)
	var cil := CylinderMesh.new()
	cil.top_radius = 0.1
	cil.bottom_radius = 0.28
	cil.height = ALTO_HAZ
	cil.cap_top = false
	cil.cap_bottom = false
	cil.radial_segments = 12
	haz = Formas.malla(cil, mat_haz, Vector3(0, ALTO_HAZ * 0.5 + 0.2, 0))
	haz.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(haz)

	luz = OmniLight3D.new()
	luz.light_color = color
	luz.light_energy = 2.2
	luz.omni_range = 5.0
	visual.add_child(luz)

	var chispas := Formas.particulas(color, 24, 1.4, 0.45, 0.05, Vector3(0, 0.8, 0), 0.4, 6.0)
	visual.add_child(chispas)


func _process(delta: float) -> void:
	if calmed:
		return
	t += delta
	var agitacion := clampf(Vector2(velocity.x, velocity.z).length() / maxf(speed, 0.1), 0.0, 1.0)
	visual.position.y = 0.45 + sin(t * (3.0 + agitacion * 5.0)) * 0.12
	cristal.rotate_y(delta * (2.5 + agitacion * 8.0))
	# Latido: el halo, la luz y el haz pulsan para llamar la atención
	var latido := 0.5 + 0.5 * sin(t * 4.0)
	halo.scale = Vector3.ONE * (1.0 + 0.35 * latido)
	luz.light_energy = 1.8 + 1.2 * latido
	mat_haz.set_shader_parameter("intensidad", 0.7 + 0.6 * latido)


func _physics_process(delta: float) -> void:
	if calmed or player == null:
		return
	if not is_on_floor():
		velocity.y -= gravity * delta

	var to_player := player.global_position - global_position
	var dy := absf(to_player.y)
	to_player.y = 0.0
	var dist := to_player.length()
	var detect_range: float = run_detect if player.get("is_running") else walk_detect

	if dist <= detect_range and dist > 1.0 and dy < 3.0:
		var dir := to_player.normalized()
		if flee_from_player:
			dir = -dir
		velocity.x = dir.x * speed
		velocity.z = dir.z * speed
		rotation.y = atan2(dir.x, dir.z)
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed)
		velocity.z = move_toward(velocity.z, 0.0, speed)
	move_and_slide()


func on_spin(_from_pos: Vector3, _push: float) -> void:
	if calmed:
		return
	calmed = true
	set_physics_process(false)
	haz.visible = false
	luz.light_energy = 4.0
	var cs := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if cs:
		cs.set_deferred("disabled", true)
	Formas.estallido(get_parent(), visual.global_position, color, 30)
	var tw := create_tween()
	tw.tween_property(visual, "position:y", visual.position.y + 1.6, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(visual, "scale", Vector3.ONE * 1.6, 0.35)
	tw.tween_property(visual, "scale", Vector3.ONE * 0.01, 0.25)
	tw.finished.connect(queue_free)
	Game.register_calm()
