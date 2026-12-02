@tool
extends Node3D

## Choose a texture set in the Inspector. All balls remain ordinary scene instances.
@export_enum("Standard American 8-ball", "Theme 01") var theme: int = 0:
	set(value):
		theme = value
		if is_node_ready():
			_apply_theme()

const WHITE_TEXTURE = preload("res://assets/pool table/C4D/tex/ball_white_base_color.png")
const STANDARD_TEXTURES = [
	preload("res://assets/pool table/C4D/tex/ball_01_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_02_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_03_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_04_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_05_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_06_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_07_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_08_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_09_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_10_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_11_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_12_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_13_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_14_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/ball_15_base_color.png"), 
]
const THEME_01_TEXTURES = [
	preload("res://assets/pool table/C4D/tex/balltheme01_01_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_02_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_03_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_04_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_05_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_06_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_07_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_08_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_09_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_10_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_11_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_12_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_13_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_14_base_color.png"), 
	preload("res://assets/pool table/C4D/tex/balltheme01_15_base_color.png"), 
]

func _ready() -> void:
	_apply_theme()

func _apply_theme() -> void:
	for child in get_children():
		if not child is RigidBody3D:
			continue
		var node_name := String(child.name)
		var texture: Texture2D
		if node_name == "CueBall":
			texture = WHITE_TEXTURE
		elif node_name.begins_with("Ball"):
			var number := node_name.substr(4).to_int()
			if number < 1 or number > 15:
				continue
			texture = THEME_01_TEXTURES[number - 1] if theme == 1 else STANDARD_TEXTURES[number - 1]
		else:
			continue
		var mesh := _find_mesh(child)
		if mesh == null:
			push_warning("BallSet: no mesh found in " + node_name)
			continue
		var material := StandardMaterial3D.new()
		if mesh.mesh != null and mesh.mesh.get_surface_count() > 0:
			var original := mesh.get_active_material(0) as StandardMaterial3D
			if original != null:
				material = original.duplicate() as StandardMaterial3D
		material.albedo_color = Color.WHITE
		material.albedo_texture = texture
		mesh.material_override = material

func _find_mesh(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for child in node.get_children():
		var result := _find_mesh(child)
		if result != null:
			return result
	return null
