# res://tests/test_save_service.gd
# 运行：godot --headless --path . --script res://tests/test_save_service.gd
# M2-4：SaveService 进度解锁纯逻辑 + 星级 + 版本化存档读写/损坏回退测试。
extends SceneTree

const TEST_PATH := "user://test_save_m24.json"

var passed := 0
var failed := 0

func _initialize() -> void:
	for t: String in [
		"test_default_progress",
		"test_stage_status_initial",
		"test_win_unlocks_next",
		"test_loss_and_draw_no_unlock",
		"test_clear_stage3_all_clear",
		"test_compute_stars",
		"test_best_stars_only_up",
		"test_roundtrip",
		"test_missing_file_fallback",
		"test_corrupt_primary_bak_fallback",
		"test_corrupt_both_fallback",
		"test_newer_version_fallback",
		"test_settings_persist",
		"test_flush_persist_hook_and_timeout",
	]:
		if await call(t) != true:
			failed += 1
			push_error("FAIL %s: did not finish (runtime error?)" % t)
	_cleanup()
	print("Results: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

func assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %s, got %s" % [label, expected, actual])

func assert_true(cond: bool, label: String) -> void:
	assert_eq(cond, true, label)

func _cleanup() -> void:
	for suffix: String in ["", ".bak", ".tmp"]:
		var p := ProjectSettings.globalize_path(TEST_PATH + suffix)
		if FileAccess.file_exists(TEST_PATH + suffix):
			DirAccess.remove_absolute(p)

func _stages() -> Array:
	return DataRepository.load_table("stages")["stages"]

# --- 纯逻辑：进度与星级 ----------------------------------------------------

func test_default_progress() -> bool:
	var d: Dictionary = SaveService.default_progress()
	assert_eq(d["version"], 1, "默认版本=1")
	assert_eq(d["unlockedStage"], "stage_01", "初始只解锁第1关")
	assert_eq((d["clearedStages"] as Dictionary).is_empty(), true, "初始无通关")
	assert_eq(d["settings"]["replaySpeed"], "normal", "默认回放速度 normal")
	return true

func test_stage_status_initial() -> bool:
	var d: Dictionary = SaveService.default_progress()
	assert_eq(SaveService.stage_status(d, "stage_01", _stages()), "available", "第1关可挑战")
	assert_eq(SaveService.stage_status(d, "stage_02", _stages()), "locked", "第2关未解锁")
	assert_eq(SaveService.stage_status(d, "stage_03", _stages()), "locked", "第3关未解锁")
	return true

func test_win_unlocks_next() -> bool:
	var d: Dictionary = SaveService.default_progress()
	SaveService.apply_win(d, "stage_01", 2, _stages())
	assert_eq(SaveService.stage_status(d, "stage_01", _stages()), "cleared", "胜利后第1关已通关")
	assert_eq(SaveService.stage_status(d, "stage_02", _stages()), "available", "胜利解锁第2关")
	assert_eq(SaveService.stage_status(d, "stage_03", _stages()), "locked", "第3关仍未解锁")
	assert_eq(int(d["clearedStages"]["stage_01"]), 2, "记录星级2")
	return true

func test_loss_and_draw_no_unlock() -> bool:
	var d: Dictionary = SaveService.default_progress()
	var before: Dictionary = d.duplicate(true)
	SaveService.apply_result(d, "stage_01", "L", 0, _stages())
	SaveService.apply_result(d, "stage_01", "", 0, _stages())
	assert_eq(d, before, "失败与平局均不改变进度")
	return true

func test_clear_stage3_all_clear() -> bool:
	var d: Dictionary = SaveService.default_progress()
	SaveService.apply_win(d, "stage_01", 1, _stages())
	SaveService.apply_win(d, "stage_02", 1, _stages())
	SaveService.apply_win(d, "stage_03", 1, _stages())
	assert_eq(SaveService.all_cleared(d, _stages()), true, "三关全通")
	assert_eq(SaveService.total_stars(d), 3, "总星数3")
	assert_eq(SaveService.stage_status(d, "stage_03", _stages()), "cleared", "第3关已通关")
	return true

func test_compute_stars() -> bool:
	var balance: Dictionary = DataRepository.load_table("balance")
	assert_eq(SaveService.compute_stars("L", 6, 3, balance), 0, "失败0星")
	assert_eq(SaveService.compute_stars("", 6, 3, balance), 0, "平局0星")
	assert_eq(SaveService.compute_stars("R", 4, 20, balance), 1, "胜利有损慢速1星")
	assert_eq(SaveService.compute_stars("R", 6, 20, balance), 2, "全员存活2星")
	assert_eq(SaveService.compute_stars("R", 4, 10, balance), 2, "快速但有损2星")
	assert_eq(SaveService.compute_stars("R", 6, 10, balance), 3, "全员存活且快速3星")
	return true

func test_best_stars_only_up() -> bool:
	var d: Dictionary = SaveService.default_progress()
	SaveService.apply_win(d, "stage_01", 3, _stages())
	SaveService.apply_win(d, "stage_01", 1, _stages())
	assert_eq(int(d["clearedStages"]["stage_01"]), 3, "最佳星级只升不降")
	return true

# --- 存档读写 --------------------------------------------------------------

func test_roundtrip() -> bool:
	_cleanup()
	var s := SaveService.new(TEST_PATH)
	var d: Dictionary = SaveService.default_progress()
	SaveService.apply_win(d, "stage_01", 2, _stages())
	d["settings"]["replaySpeed"] = "fast"
	assert_eq(s.save(d), OK, "保存成功")
	var loaded: Dictionary = s.load_or_default()
	assert_eq(loaded["version"], 1, "往返版本")
	assert_eq(loaded["unlockedStage"], "stage_02", "往返解锁进度")
	assert_eq(int(loaded["clearedStages"]["stage_01"]), 2, "往返星级(int归一化)")
	assert_eq(loaded["settings"]["replaySpeed"], "fast", "往返设置")
	return true

func test_missing_file_fallback() -> bool:
	_cleanup()
	var s := SaveService.new(TEST_PATH)
	var d: Dictionary = s.load_or_default()
	assert_eq(d, SaveService.default_progress(), "缺失文件回退初始进度")
	return true

func test_corrupt_primary_bak_fallback() -> bool:
	_cleanup()
	var s := SaveService.new(TEST_PATH)
	var good: Dictionary = SaveService.default_progress()
	SaveService.apply_win(good, "stage_01", 2, _stages())
	s.save(good)
	s.save(good)  # 第二次写入后 .bak 为上一份完整存档
	var f := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	f.store_string("{\"version\": 1, \"unlocked")  # 截断损坏主文件
	f.close()
	var loaded: Dictionary = s.load_or_default()
	assert_eq(loaded["unlockedStage"], "stage_02", "主文件损坏回退.bak")
	return true

func test_corrupt_both_fallback() -> bool:
	_cleanup()
	var s := SaveService.new(TEST_PATH)
	for p: String in [TEST_PATH, TEST_PATH + ".bak"]:
		var f := FileAccess.open(p, FileAccess.WRITE)
		f.store_string("not json at all")
		f.close()
	var d: Dictionary = s.load_or_default()
	assert_eq(d, SaveService.default_progress(), "双损坏回退初始进度不崩溃")
	return true

func test_newer_version_fallback() -> bool:
	_cleanup()
	var f := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"version": 99, "unlockedStage": "stage_03", "clearedStages": {}, "settings": {"replaySpeed": "normal"}}))
	f.close()
	var s := SaveService.new(TEST_PATH)
	var d: Dictionary = s.load_or_default()
	assert_eq(d, SaveService.default_progress(), "版本过新拒绝并回退初始进度")
	return true

func test_settings_persist() -> bool:
	_cleanup()
	var s := SaveService.new(TEST_PATH)
	var d: Dictionary = s.load_or_default()
	d["settings"]["replaySpeed"] = "slow"
	s.save(d)
	var s2 := SaveService.new(TEST_PATH)
	assert_eq(s2.load_or_default()["settings"]["replaySpeed"], "slow", "新实例读取设置持久化")
	return true

## M4-2a P1（V4 瞬刷丢进度）：flush_persist 落盘确认钩子。
## 非 Web 平台立即回调；Web 平台由注入的 persist_hook 驱动（headless 用假钩子模拟异步）。
## 注意：GDScript lambda 捕获局部标量是值拷贝，计数一律用数组容器。
func test_flush_persist_hook_and_timeout() -> bool:
	_cleanup()
	await process_frame
	var s := SaveService.new(TEST_PATH)
	# ① 默认钩子（非 Web）：立即完成
	var done := [false]
	s.flush_persist(func(): done[0] = true)
	assert_true(done[0], "默认钩子同帧完成")
	# ② 注入延迟钩子：完成前 pending，完成后回调恰一次
	var fired := [0]
	s.persist_hook = func(cb: Callable) -> void:
		var t: SceneTreeTimer = create_timer(0.05)
		t.timeout.connect(cb, CONNECT_ONE_SHOT)
	s.flush_persist(func(): fired[0] += 1)
	assert_true(s.persist_pending, "延迟钩子期间 pending=true")
	assert_eq(fired[0], 0, "落盘未完成不回调")
	var guard: SceneTreeTimer = create_timer(1.0)
	var expired := [false]
	guard.timeout.connect(func(): expired[0] = true)
	while not expired[0] and fired[0] == 0:
		await process_frame
	assert_eq(fired[0], 1, "落盘完成后回调恰一次")
	assert_true(not s.persist_pending, "完成后 pending=false")
	# ③ 超时兜底：钩子永不回调 → 超时后仍完成（不永久卡死）
	var fired2 := [0]
	s.persist_hook = func(_cb: Callable) -> void: pass  # 永不完成
	s.flush_persist(func(): fired2[0] += 1, 0.1)
	var guard2: SceneTreeTimer = create_timer(0.6)
	var timed_out := [false]
	guard2.timeout.connect(func(): timed_out[0] = true)
	while not timed_out[0] and fired2[0] == 0:
		await process_frame
	assert_eq(fired2[0], 1, "钩子失效时超时兜底仍完成")
	assert_true(not s.persist_pending, "超时后 pending=false")
	# ④ pending 期间重复 flush：挂到同一次确认，各自恰一次回调
	var fired3 := [0]
	s.persist_hook = func(_cb: Callable) -> void: pass
	s.flush_persist(func(): fired3[0] += 1, 0.05)
	s.flush_persist(func(): fired3[0] += 1, 0.05)
	var guard3: SceneTreeTimer = create_timer(0.3)
	var t3 := [false]
	guard3.timeout.connect(func(): t3[0] = true)
	while not t3[0] and fired3[0] < 2:
		await process_frame
	assert_eq(fired3[0], 2, "重复 flush 两个回调各恰一次")
	assert_true(not s.persist_pending, "重复 flush 结束后 pending=false")
	return true
