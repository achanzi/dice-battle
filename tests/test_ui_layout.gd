extends SceneTree

## M2-3a：主战斗场景多尺寸无头布局测试（godot-ui-control Pattern 4）。
## 基准 1280×720，stretch mode=canvas_items / aspect=expand：
## 更宽窗口 → UI 可用宽度增大；更高窗口 → 可用高度增大。
## M4-2a 补充「可读性」断言：控件在屏内 ≠ 可读。顺序条曾被 ScrollContainer
## 压成 1px 宽的竖排单字（全部控件仍在屏内、焦点也在，旧判据抓不到），
## 故额外校验战斗界面关键控件的实际渲染宽高。

const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(1280, 960)]
const ORDER_LABEL_MIN_W := 100.0   # 顺序条一行至少能横排显示「R1 破阵·烬→下一」
const ORDER_LABEL_MAX_H := 40.0    # 超过说明被压成多行竖排
const CARD_MIN_H := 60.0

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
		# M4-2a：进第 1 关，检查战斗界面关键控件可读性
		var select: Control = ui.get_child(0)
		select._cards["stage_01"].pressed.emit()
		await process_frame
		await process_frame
		var bv: Control = ui.get_child(0)
		for i in range(bv._order_labels.size()):
			var lbl: Label = bv._order_labels[i]
			var r := lbl.get_global_rect()
			if r.size.x >= ORDER_LABEL_MIN_W and r.size.y <= ORDER_LABEL_MAX_H:
				passed += 1
			else:
				failed += 1
				push_error("order label %d unreadable at %s: rect=%s text=%s" % [i, size, r, lbl.text])
		for key: String in ["R1", "R6", "L1", "L6"]:
			var card: Button = bv._card_buttons[key]
			var cr: Rect2 = card.get_global_rect()
			if cr.size.y >= CARD_MIN_H:
				passed += 1
			else:
				failed += 1
				push_error("card %s too short at %s: %s" % [key, size, cr])
			# M4-2a：血条必须贴卡片底边、几乎横贯卡片宽度。
			# Button 是容器，直接 add_child 的 ProgressBar 会被按最小尺寸居中，
			# 在卡片正中拉出一条灰条把文字切成两半（截图实测），旧「在屏内」判据抓不到。
			var bar: ProgressBar = bv._hp_bars[key]
			var br: Rect2 = bar.get_global_rect()
			if br.size.y <= 12.0 and br.size.x >= cr.size.x * 0.85 \
					and br.position.y >= cr.position.y + cr.size.y * 0.75 \
					and br.end.y <= cr.end.y + 1.0:
				passed += 1
			else:
				failed += 1
				push_error("hp bar %s not at card bottom at %s: bar=%s card=%s" % [key, size, br, cr])
		# M4-2a：确认层可读性——必须有不透明底（否则文字压在战场卡片上）、
		# 两按钮横向并排且都在屏内、遮罩铺满全屏拦鼠标。
		bv._auto_btn.pressed.emit()
		bv._lock_btn.pressed.emit()
		await process_frame
		await process_frame
		var cp: Control = bv._confirm_panel
		if cp.visible and screen.encloses(cp.get_global_rect()):
			passed += 1
		else:
			failed += 1
			push_error("confirm overlay not full-screen at %s: %s" % [size, cp.get_global_rect()])
		var ok_r: Rect2 = bv._confirm_ok_btn.get_global_rect()
		var cancel_r: Rect2 = bv._confirm_cancel_btn.get_global_rect()
		if screen.encloses(ok_r) and screen.encloses(cancel_r):
			passed += 1
		else:
			failed += 1
			push_error("confirm buttons off-screen at %s" % size)
		if absf(ok_r.position.y - cancel_r.position.y) <= 2.0 and cancel_r.position.x > ok_r.position.x:
			passed += 1
		else:
			failed += 1
			push_error("confirm buttons not side-by-side at %s: %s / %s" % [size, ok_r, cancel_r])
		var box: PanelContainer = bv._confirm_ok_btn.get_parent().get_parent().get_parent() as PanelContainer
		var sb: StyleBox = box.get_theme_stylebox("panel")
		if sb is StyleBoxFlat and (sb as StyleBoxFlat).bg_color.a >= 0.99:
			passed += 1
		else:
			failed += 1
			push_error("confirm box has no opaque background at %s" % size)
		vp.free()
	print("Results: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _inside_scroll(c: Control) -> bool:
	var p := c.get_parent()
	while p != null:
		if p is ScrollContainer:
			return true
		p = p.get_parent()
	return false
