extends Control
## Procedural Stronghold-Crusader-inspired menu artwork: parchment/stone
## backdrop wash and a heraldic shield with crossed swords and a keep.

var crest_mode: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


func _draw() -> void:
	if crest_mode:
		_draw_crest()
	else:
		_draw_backdrop()


func _draw_backdrop() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	# Warm cinematic wash + smooth darkening on the right behind the RTL panel.
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.04, 0.02, 0.08), true)
	var strips := 256
	var span := w * 0.64
	var strip_w := span / float(strips)
	for i in strips:
		var t := (float(i) + 0.5) / float(strips)
		var x := w - span + float(i) * strip_w
		var alpha := smoothstep(0.0, 1.0, t) * 0.66
		draw_rect(Rect2(x, 0.0, strip_w + 0.25, h), Color(0.065, 0.032, 0.014, alpha), true)
	# Top/bottom decorative trims.
	draw_rect(Rect2(0.0, 0.0, w, 14.0), Color(0.08, 0.045, 0.02, 0.82), true)
	draw_rect(Rect2(0.0, 0.0, w, 3.0), Color(0.82, 0.65, 0.36, 0.95), true)
	draw_rect(Rect2(0.0, h - 16.0, w, 16.0), Color(0.08, 0.045, 0.02, 0.82), true)
	draw_rect(Rect2(0.0, h - 3.0, w, 3.0), Color(0.82, 0.65, 0.36, 0.95), true)
	# Corner flourishes.
	var gold := Color(0.85, 0.68, 0.38, 0.9)
	for strip_i in 3:
		var inset := 20.0 + float(strip_i) * 7.0
		var col := Color(gold.r, gold.g, gold.b, 0.7 - float(strip_i) * 0.18)
		draw_line(Vector2(inset, 38.0), Vector2(inset + 74.0, 38.0), col, 2.0, true)
		draw_line(Vector2(inset, 38.0), Vector2(inset, 110.0), col, 2.0, true)
		draw_line(Vector2(w - inset, 38.0), Vector2(w - inset - 74.0, 38.0), col, 2.0, true)
		draw_line(Vector2(w - inset, 38.0), Vector2(w - inset, 110.0), col, 2.0, true)
		draw_line(Vector2(inset, h - 42.0), Vector2(inset + 74.0, h - 42.0), col, 2.0, true)
		draw_line(Vector2(inset, h - 42.0), Vector2(inset, h - 114.0), col, 2.0, true)
		draw_line(Vector2(w - inset, h - 42.0), Vector2(w - inset - 74.0, h - 42.0), col, 2.0, true)
		draw_line(Vector2(w - inset, h - 42.0), Vector2(w - inset, h - 114.0), col, 2.0, true)
		draw_circle(Vector2(inset + 84.0, 38.0), 3.5, col)
		draw_circle(Vector2(w - inset - 84.0, 38.0), 3.5, col)
		draw_circle(Vector2(inset + 84.0, h - 42.0), 3.5, col)
		draw_circle(Vector2(w - inset - 84.0, h - 42.0), 3.5, col)


func _poly(points: Array, color: Color) -> void:
	var packed := PackedVector2Array()
	for p in points:
		packed.append(p)
	draw_colored_polygon(packed, color)


func _draw_crest() -> void:
	var c := size * 0.5
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var gold := Color(0.88, 0.70, 0.36)
	var cream := Color(0.96, 0.87, 0.66)
	var dark := Color(0.17, 0.10, 0.06)
	var steel := Color(0.78, 0.80, 0.80)
	# Sunburst halo.
	for i in 18:
		var ang := TAU * float(i) / 18.0
		var inner := 49.0
		var outer := 58.0 if i % 2 == 0 else 54.0
		draw_line(c + Vector2(cos(ang), sin(ang)) * inner, c + Vector2(cos(ang), sin(ang)) * outer, Color(gold.r, gold.g, gold.b, 0.55), 2.0, true)
	# Crossed swords behind the shield.
	for side in [-1.0, 1.0]:
		var dir := Vector2(side * 0.84, 0.54)
		var up := Vector2(-dir.y, dir.x) * 3.4
		var p0 := c + dir * 46.0
		var p1 := c - dir * 42.0
		_poly([p1 - up, p1 + up, p0 + up * 0.45, p0 - up * 0.45], steel)
		# Guard and grip.
		var guard_c := c + dir * 36.0
		var d2 := Vector2(-dir.x, -dir.y)
		draw_line(guard_c - d2 * 13.0, guard_c + d2 * 13.0, gold, 5.0, true)
		draw_line(guard_c + dir * 2.0, guard_c + dir * 25.0, Color(0.42, 0.25, 0.13), 5.0, true)
		draw_circle(guard_c + dir * 27.0, 3.8, gold)
	# Shield outer highlight + body.
	var shield := [
		c + Vector2(-33.0, -41.0), c + Vector2(33.0, -41.0),
		c + Vector2(36.0, -8.0), c + Vector2(28.0, 22.0),
		c + Vector2(0.0, 46.0), c + Vector2(-28.0, 22.0),
		c + Vector2(-36.0, -8.0),
	]
	_poly(shield, Color(0.95, 0.80, 0.48))
	var inner_shield: Array = []
	for p in shield:
		inner_shield.append(c + (p - c) * 0.90)
	_poly(inner_shield, Color(0.40, 0.22, 0.12))
	var inner2: Array = []
	for p in shield:
		inner2.append(c + (p - c) * 0.82)
	_poly(inner2, dark)
	# Keep silhouette on the shield (three crenellated towers + gate + keep).
	var base_y := c.y + 22.0
	draw_rect(Rect2(c.x - 21.0, base_y - 17.0, 42.0, 17.0), cream, true)
	draw_rect(Rect2(c.x - 24.0, base_y - 30.0, 13.0, 30.0), cream, true)
	draw_rect(Rect2(c.x + 11.0, base_y - 30.0, 13.0, 30.0), cream, true)
	draw_rect(Rect2(c.x - 10.0, base_y - 38.0, 20.0, 38.0), cream, true)
	for i in 3:
		draw_rect(Rect2(c.x - 24.0 + float(i) * 5.0, base_y - 34.5, 3.6, 4.5), cream, true)
		draw_rect(Rect2(c.x + 11.0 + float(i) * 5.0, base_y - 34.5, 3.6, 4.5), cream, true)
	for i in 4:
		draw_rect(Rect2(c.x - 10.0 + float(i) * 5.0, base_y - 42.5, 3.8, 4.5), cream, true)
	# Gate arch (dark cutout) and small flags.
	draw_rect(Rect2(c.x - 4.0, base_y - 13.0, 8.0, 13.0), dark, true)
	draw_circle(Vector2(c.x, base_y - 13.0), 4.0, dark)
	for pole_x in [c.x - 17.5, c.x + 17.5]:
		draw_line(Vector2(pole_x, base_y - 33.0), Vector2(pole_x, base_y - 49.0), gold, 2.0, true)
		_poly([Vector2(pole_x, base_y - 49.0), Vector2(pole_x + 10.0, base_y - 46.5), Vector2(pole_x, base_y - 43.5)], Color(0.78, 0.20, 0.15))
	# Laurel dots around shield bottom.
	for i in 11:
		var ang2 := lerpf(0.22, PI - 0.22, float(i) / 10.0)
		var p := c + Vector2(cos(ang2) * 48.0, sin(ang2) * 44.0 + 2.0)
		draw_circle(p, 2.6, Color(gold.r, gold.g, gold.b, 0.72))
