extends SceneTree

## M2-4 验证驱动（窗口运行，非 headless）：
##   Godot_v4.7.2 --path . --script res://tests/ui_progress_play.gd
## 模式由环境变量或默认：
##   默认 play 模式：真实 user://save.json，参谋自动打三关，验证解锁/星级/横幅+截图。
##   本脚本不删真实存档；reset 需显式传 --reset（在 _initialize 里检测命令行）。

var _passed := 0
var _failed := 0
var _gr: Control

func _initialize() -> void:
	if "--reset" in OS.get_cmdline_user_args():
		for suffix: String in ["", ".bak", ".tmp"]:
			var p := "user://save.json" + suffix
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		print("save reset done")
		quit(0)
		return
	DirAccess.open("res://").make_dir_recursive("screenshots")
	var packed: PackedScene = load("res://scenes/main.tscn")
	_gr = packed.instantiate()
	root.add_child(_gr)
	await process_frame
	await process_frame
	await _shot("m24_01_select_initial")
	var select: Control = _gr.get_child(0)
	_check(select._cards["stage_02"].disabled, "初始第2关锁定")
	_check(select._cards["stage_03"].disabled, "初始第3关锁定")

	for i in range(3):
		var stage_id: String = "stage_0%d" % (i + 1)
		select = _gr.get_child(0)
		_check(not select._cards[stage_id].disabled, "第%d关可挑战" % (i + 1))
		select._cards[stage_id].pressed.emit()
		await process_frame
		var bv: Control = _gr.get_child(0)
		_check(bv._stage_id == stage_id, "进入第%d关战斗" % (i + 1))
		var rounds := 0
		while bv._phase != "end" and rounds < 35:
			bv._auto_btn.pressed.emit()
			bv._lock_btn.pressed.emit()
			await process_frame
			bv._confirm_ok_btn.pressed.emit()  # M4-2a：锁定前确认
			if bv._phase != "replay":
				_check(false, "第%d关锁定失败" % (i + 1))
				break
			# 第1关第1回合演示自动播放速度档（fast），其余瞬间播完
			if i == 0 and rounds == 0:
				bv.replay_speed = "fast"
				bv._playall_btn.pressed.emit()  # 开自动
				var guard := 0
				while bv._phase == "replay" and guard < 600:
					await process_frame
					guard += 1
				_check(bv._phase != "replay", "自动播放按速度档完成回合")
			else:
				while bv._phase == "replay":
					bv._on_next()
			rounds += 1
			await process_frame
		_check(bv._phase == "end", "第%d关在限内结束（%d回合）" % [i + 1, rounds])
		var st: Dictionary = bv._session.get_public_state()
		_check(st["winner"] == "R", "第%d关胜利" % (i + 1))
		_check(bv._result_panel.visible, "结果面板出现")
		await _shot("m24_0%d_stage%d_result" % [i + 2, i + 1])
		# 结果面板按钮：胜利有下一关（第3关无）
		_check(bv._next_stage_btn.visible == (i < 2), "下一关按钮可见性正确")
		# 返回选关验证进度
		bv._back_btn.pressed.emit()
		await process_frame
		select = _gr.get_child(0)
		_check(select._cards[stage_id].text.contains("已通关"), "第%d关显示已通关" % (i + 1))
		if i < 2:
			_check(not select._cards["stage_0%d" % (i + 2)].disabled, "胜利解锁下一关")
		await _shot("m24_0%d_select_after%d" % [i + 5, i + 1])

	select = _gr.get_child(0)
	_check(select._banner.text.contains("全部通关"), "全部通关横幅")
	await _shot("m24_08_all_clear")
	# 存档落盘核对
	var s := SaveService.new()
	var d: Dictionary = s.load_or_default()
	_check(SaveService.all_cleared(d, DataRepository.load_table("stages")["stages"]), "存档记录三关全通")
	print("UI progress play results: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("PASS %s" % label)
	else:
		_failed += 1
		push_error("FAIL %s" % label)

func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("res://screenshots/%s.png" % shot_name)
	print("shot saved: screenshots/%s.png" % shot_name)
