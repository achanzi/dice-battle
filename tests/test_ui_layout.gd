extends SceneTree

## M2-3a：主战斗场景多尺寸无头布局测试（godot-ui-control Pattern 4）。
## 基准 1280×720，stretch mode=canvas_items / aspect=expand：
## 更宽窗口 → UI 可用宽度增大；更高窗口 → 可用高度增大。

const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1280, 960)]

func _initialize() -> void:
	var failed := 0
	var passed := 0
	for size in SIZES:
		var vp := SubViewport.new()
		vp.size = size
		root.add_child(vp)
		var packed: PackedScene = load("res://scenes/main.tscn")
		var ui: Control = packed.instantiate()
		vp.add_child(ui)
		await process_frame
		await process_frame
		var screen := Rect2(Vector2.ZERO, Vector2(size))
		for node in ui.find_children("*", "Control", true, false):
			var c := node as Control
			if not c.is_visible_in_tree():
				continue
			if _inside_scroll(c):
				continue  # ScrollContainer 子内容允许超出容器
			if screen.encloses(c.get_global_rect()):
				passed += 1
			else:
				failed += 1
				push_error("off-screen at %s: %s rect=%s" % [size, ui.get_path_to(c), c.get_global_rect()])
		if vp.gui_get_focus_owner() != null:
			passed += 1
		else:
			failed += 1
			push_error("nothing focused at %s" % size)
		vp.free()
	print("UI layout results: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _inside_scroll(c: Control) -> bool:
	var p := c.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false
