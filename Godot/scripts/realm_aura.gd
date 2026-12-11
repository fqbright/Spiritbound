extends Control

var realm_tier: int = 0
var rot: float = 0.0

const REALM_COLORS := [
	Color("5eead4"), # 炼气
	Color("60a5fa"), # 筑基
	Color("fbbf24"), # 金丹
	Color("c084fc"), # 元婴
	Color("f43f5e"), # 化神
	Color("ffd700"), # 渡劫
]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(120, 48)
	size = custom_minimum_size
	pivot_offset = size * 0.5

func _process(delta: float) -> void:
	rot += delta * (0.8 + float(realm_tier) * 0.2)
	queue_redraw()

func get_ellipse_radii() -> Vector2:
	return Vector2(size.x * 0.44, size.y * 0.38)

func _draw_ellipse_ring(center: Vector2, rx: float, ry: float, col: Color, width: float, segments: int = 40) -> void:
	var seg_count: int = maxi(8, segments)
	var pts := PackedVector2Array()
	pts.resize(seg_count + 1)
	for i in range(seg_count + 1):
		var a: float = float(i) * (TAU / float(seg_count))
		pts[i] = center + Vector2(cos(a) * rx, sin(a) * ry)
	draw_polyline(pts, col, width, true)

func _draw() -> void:
	var center := size * 0.5
	var tier := clampi(realm_tier, 0, 5)
	var col: Color = REALM_COLORS[tier]
	var radii: Vector2 = get_ellipse_radii()
	var rx: float = radii.x
	var ry: float = radii.y

	# Elliptical ground perspective aura
	var base_ring_col := Color(col.r, col.g, col.b, 0.35)
	_draw_ellipse_ring(center, rx, ry, base_ring_col, 2.0, 40)

	# Tier-specific orbital formations
	var points := 4 + tier * 2
	for i in range(points):
		var a := rot + float(i) * (TAU / float(points))
		var pt := center + Vector2(cos(a) * rx, sin(a) * ry)
		var orb_r := 2.5 + float(tier) * 0.5
		draw_circle(pt, orb_r, Color(col.r, col.g, col.b, 0.85))

	if tier >= 3:
		# Inner rotating sacred ring for Nascent Soul and above
		var inner_col := Color(col.r, col.g, col.b, 0.5)
		_draw_ellipse_ring(center, rx * 0.65, ry * 0.65, inner_col, 1.5, 32)

	if tier == 5:
		# Tribulation Taiji Core
		var taiji_col := Color(1.0, 0.95, 0.6, 0.75)
		draw_circle(center, 4.0, taiji_col)
