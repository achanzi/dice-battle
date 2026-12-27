extends SceneTree

## M2-3a 验证驱动：窗口运行主场景，按按钮 pressed 信号路径自动操作打完一关，
## 关键步骤截图到 res://screenshots/。运行（非 headless）：
##   Godot_v4.7.2 --path . --script res://tests/ui_autoplay.gd
## 仅驱动 UI 信号与读取显示状态，不触碰 core 规则。

var _passed := 0
var _failed := 0
var _ui: Control
var _gr: Control

func _initialize() -> void:
	DirAccess.open("res://").make_dir_recursive("screenshots")
	var packed: PackedScene = load("res://scenes/main.tscn")
	_gr = packed.instantiate()
	root.add_child(_gr)
	await process_frame
	await process_frame
	# M2-4 起主场景根节点是 GameRoot（选关→战斗），需先进第 1 关拿到 BattleView。
	var select: Control = _gr.get_child(0)
	await _shot("00_stage_select")
	select._cards["stage_01"].pressed.emit()
	await process_frame
	await process_frame
	_ui = _gr.get_child(0)
	await _shot("01_initial")
	_check(_ui._phase == "prepare", "初始为准备阶段")
	_check(_ui._round_label.text.contains("第 1 回合"), "顶部显示回合数")

	# 手动分配：骰6 → 我方1号（射手）
	_ui._dice_buttons[6].pressed.emit()
	_ui._card_buttons["R1"].pressed.emit()
	_check(int(_ui._plan["actions"][1]["die"]) == 6, "点击骰子→点击英雄完成分配")
	_check(_ui._dice_buttons[6].disabled, "已用骰子在池中禁用")

	# 能量不足技能禁用：选中2号法师（技能耗能4，当前能量1）
	_ui._card_buttons["R2"].pressed.emit()
	_check(_ui._skill_active_btn.disabled, "能量不足时技能按钮禁用")
	_check(_ui._skill_active_btn.tooltip_text.contains("能量不足"), "禁用原因说明能量不足")
	await _shot("02_skill_disabled")

	# 撤销：回到未分配
	_ui._undo_btn.pressed.emit()
	_check(not _ui._plan["actions"].has(1), "撤销恢复分配前状态")

	# 再分配两枚后清空
	_ui._dice_buttons[5].pressed.emit()
	_ui._card_buttons["R6"].pressed.emit()
	_ui._dice_buttons[4].pressed.emit()
	_ui._card_buttons["R3"].pressed.emit()
	_check(_ui._plan["actions"].size() == 2, "两枚骰子分配成功")
	_ui._clear_btn.pressed.emit()
	_check(_ui._plan["actions"].is_empty(), "清空移除全部分配")

	# 锁定就绪门槛：方案不完整时锁定禁用
	_check(_ui._lock_btn.disabled, "方案不完整时锁定按钮禁用")

	# 参谋自动分配 → 锁定 → 下一步×3 → 播放到底
	_ui._auto_btn.pressed.emit()
	var readiness: Dictionary = _ui._vm.lock_readiness("R", _ui._plan)
	_check(bool(readiness["ready"]), "参谋方案通过合法性校验")
	await _shot("03_plan_ready")
	# M4-2a：锁定前确认层。先点锁定 → 弹确认（仍在准备阶段），确认后才结算。
	_ui._lock_btn.pressed.emit()
	_check(_ui._confirm_panel.visible, "点锁定先弹出确认层")
	_check(_ui._phase == "prepare", "确认前仍处准备阶段（未提交结算）")
	_check(_ui._undo_btn.disabled and _ui._auto_btn.disabled, "确认层打开时编辑操作禁用")
	await _shot("03b_lock_confirm")
	# 取消：回到准备阶段，方案保留
	_ui._confirm_cancel_btn.pressed.emit()
	_check(not _ui._confirm_panel.visible and _ui._phase == "prepare", "取消确认回到准备阶段")
	_check(not _ui._plan["actions"].is_empty(), "取消后方案保留")
	_ui._lock_btn.pressed.emit()
	await process_frame
	_ui._confirm_ok_btn.pressed.emit()
	_check(_ui._phase == "replay", "确认后进入结算播放")
	_ui._next_btn.pressed.emit()
	_ui._next_btn.pressed.emit()
	_ui._next_btn.pressed.emit()
	await _shot("04_replay")
	_ui._playall_btn.pressed.emit()

	# 后续回合：参谋→锁定（确认）→播放到底，直至胜负。
	# 自动播放是按帧计时的，必须真正等帧推进；此处用 fast 档 + 帧守卫。
	_ui.replay_speed = "fast"
	var rounds := 1
	while _ui._phase != "end" and rounds < 35:
		_ui._auto_btn.pressed.emit()
		_ui._lock_btn.pressed.emit()
		await process_frame
		_ui._confirm_ok_btn.pressed.emit()
		_ui._playall_btn.pressed.emit()
		var guard := 0
		while _ui._phase == "replay" and guard < 1200:
			await process_frame
			guard += 1
		rounds += 1
		await process_frame
	_check(_ui._phase == "end", "战斗在回合上限内结束（共 %d 回合）" % rounds)
	_check(_ui._result_panel.visible, "胜负结果面板出现")
	await _shot("05_result")

	# 日志事件类型统计
	var logtext: String = _ui._log_text.get_parsed_text()
	for t: String in ["CLASH", "MISS", "CRIT", "RETARGET", "KILL", "ENERGY"]:
		print("log contains %s: %s" % [t, logtext.contains("[%s]" % t)])
	_check(logtext.contains("[ACTION]") or logtext.contains("[KILL]"), "日志含行动记录")
	# M4-2a：结算明细行与回合摘要
	_check(logtext.contains("点数×") and logtext.contains("最终伤害"), "日志含 ACTION 结算明细（点数/最终伤害）")
	_check(logtext.contains("回合摘要"), "日志含回合结束摘要")

	# 重开本关
	_ui._restart_btn.pressed.emit()
	await process_frame
	_check(_ui._phase == "prepare" and not _ui._result_panel.visible, "重开本关回到准备阶段")
	await _shot("06_restarted")

	print("UI autoplay results: %d passed, %d failed" % [_passed, _failed])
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
