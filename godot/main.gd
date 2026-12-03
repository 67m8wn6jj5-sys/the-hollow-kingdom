extends Node2D
var hero := Vector2(320,180)
var target := Vector2(320,180)
func _input(event):
 if event is InputEventScreenTouch and event.pressed:
  target = event.position
 elif event is InputEventScreenDrag:
  target = event.position
 elif event is InputEventMouseButton and event.pressed:
  target = event.position
func _process(delta):
 hero = hero.move_toward(target, 150 * delta)
 queue_redraw()
func _draw():
 draw_rect(Rect2(0,0,640,360), Color("#24382d"))
 draw_rect(Rect2(16,16,608,328), Color("#52634b"), false, 3)
 draw_circle(hero, 12, Color("#a43c39"))
 draw_string(ThemeDB.fallback_font, Vector2(24,42), "Godot engine test - tap to move")
