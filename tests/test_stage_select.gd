# res://tests/test_stage_select.gd
# 运行：godot --headless --path . --script res://tests/test_stage_select.gd
# M2-4：选关界面状态映射 + GameRoot 流转（无头 SubViewport）。
extends SceneTree

var passed := 0
var failed := 0

func _initialize() -> void:
	for t: String in [
		"test_select_initial_states",
		"test_select_after_win",
		"test_select_all_clear_banner",
	]:
		if call(t) != true:
			failed += 1
			push_error("FAIL %s: did not finish" % t)
	await _test_game_root_flow()
	print("Results: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

func assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %s, got %s" % [label, expected, actual])

func _stages() -> Array:
	return DataRepository.load_table("stages")["stages"]

func _make_select(data: Dictionary) -> Control:
	var v: Control = load("res://view/StageSelectView.gd").new()
	root.add_child(v)
	v.setup(data, _stages())
	return v

func test_select_initial_states() -> bool:
	var v: Control = _make_select(SaveService.default_progress())
	assert_eq(v._cards["stage_01"].disabled, false, "第1关可点")
	assert_eq(v._cards["stage_02"].disabled, true, "第2关禁用")
	assert_eq(v._cards["stage_03"].disabled, true, "第3关禁用")
	assert_eq(v._cards["stage_01"].text.contains("可挑战"), true, "第1关文案可挑战")
	assert_eq(v._cards["stage_02"].text.contains("未解锁"), true, "第2关文案未解锁")
	assert_eq(v._banner.text.contains("全部通关"), false, "初始无全部通关横幅")
	v.queue_free()
	return true

func test_select_after_win() -> bool:
	var d: Dictionary = SaveService.default_progress()
	SaveService.apply_win(d, "stage_01", 2, _stages())
	var v: Control = _make_select(d)
	assert_eq(v._cards["stage_01"].text.contains("已通关"), true, "第1关已通关")
	assert_eq(v._cards["stage_01"].text.contains("★★☆"), true, "显示最佳2星")
	assert_eq(v._cards["stage_01"].disabled, false, "已通关可重打")
	assert_eq(v._cards["stage_02"].disabled, false, "第2关解锁可点")
	v.queue_free()
	return true

func test_select_all_clear_banner() -> bool:
	var d: Dictionary = SaveService.default_progress()
	SaveService.apply_win(d, "stage_01", 3, _stages())
	SaveService.apply_win(d, "stage_02", 2, _stages())
	SaveService.apply_win(d, "stage_03", 1, _stages())
	var v: Control = _make_select(d)
	assert_eq(v._banner.text.contains("全部通关"), true, "全部通关横幅出现")
	assert_eq(v._banner.text.contains("6/9"), true, "总星数6/9")
	v.queue_free()
	return true

func _test_game_root_flow() -> void:
	# GameRoot：选关→开战→返回选关；开战为全新会话（round=1，全员满血）
	var packed: PackedScene = load("res://scenes/main.tscn")
	var gr: Control = packed.instantiate()
	root.add_child(gr)
	await process_frame
	await process_frame
	assert_eq(gr.get_child_count(), 1, "初始只有选关界面")
	var select: Control = gr.get_child(0)
	assert_eq(select.get_script().resource_path.ends_with("StageSelectView.gd"), true, "初始为选关视图")
	gr._start_battle("stage_01")
	await process_frame
	var bv: Control = gr.get_child(0)
	assert_eq(bv.get_script().resource_path.ends_with("BattleView.gd"), true, "开战切到战斗视图")
	var st: Dictionary = bv._session.get_public_state()
	assert_eq(int(st["round"]), 1, "全新会话第1回合")
	var full_hp := true
	for u: Dictionary in st["teams"]["R"]:
		if int(u["hp"]) != int(u["hp_max"]):
			full_hp = false
	assert_eq(full_hp, true, "全新会话全员满血")
	if SaveService.stage_status(gr._data, "stage_02", gr._stages) == "locked":
		gr._start_battle("stage_02")  # 未解锁应被拒绝
		await process_frame
		assert_eq(gr.get_child(0).get_script().resource_path.ends_with("BattleView.gd"), true, "未解锁关卡拒绝切换")
		assert_eq(gr.get_child(0)._stage_id, "stage_01", "仍在第1关")
	else:
		# 真实存档已解锁第2关：改用必然锁定的不存在关卡验证守卫
		gr._start_battle("stage_99")
		await process_frame
		assert_eq(gr.get_child(0)._stage_id, "stage_01", "锁定关卡拒绝切换")
	bv = gr.get_child(0)
	bv.back_to_select.emit()
	await process_frame
	assert_eq(gr.get_child(0).get_script().resource_path.ends_with("StageSelectView.gd"), true, "返回选关")
	gr.queue_free()
