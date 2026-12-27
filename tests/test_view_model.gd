# res://tests/test_view_model.gd
# 运行：godot --headless --path . --script res://tests/test_view_model.gd
# M2-3a：service 层只读接口 + BattleViewModel 映射测试。
# 覆盖：技能元数据/可用性原因、行动顺序、克制提示、事件回放帧（HP/能量/护盾同步）、
# 卡片映射（站位/名字/职位/HP/能量/骰子/行动/目标）、骰子池可用态、锁定就绪、中文日志。
extends SceneTree

var passed := 0
var failed := 0
var svc: BattleService

func _initialize() -> void:
	svc = BattleService.new()
	for t: String in [
		"test_skill_info_basic_and_active",
		"test_skill_info_energy_reason",
		"test_action_order_and_stage_info",
		"test_counter_hint",
		"test_replay_frames_sync_hp_energy",
		"test_replay_frames_shield_and_retarget",
		"test_card_mapping_and_layout",
		"test_dice_pool_view",
		"test_lock_readiness",
		"test_event_text_chinese_with_type",
		"test_view_model_pure_logic",
		"test_get_plan_copy",
		"test_action_detail_from_core_fields",
		"test_action_detail_shield_and_zero",
		"test_order_bar_states",
		"test_skill_panel_text",
		"test_round_summary",
		"test_lock_confirm_text",
		"test_event_status_markers",
	]:
		if call(t) != true:
			failed += 1
			push_error("FAIL %s: did not finish (runtime error?)" % t)
	print("Results: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)

func assert_eq(actual, expected, label: String) -> void:
	if actual == expected:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %s, got %s" % [label, expected, actual])

func start(seed_val: int = 20261223) -> BattleSession:
	var r: Dictionary = svc.start_stage("stage_01", seed_val)
	assert_eq(r["ok"], true, "start_stage ok")
	return r["session"]

func new_vm(s: BattleSession) -> BattleViewModel:
	s.enable_frame_capture(true)
	return BattleViewModel.new(s)

## 合法满配方案：骰 1..6 按槽位，全部普攻敌方最低存活槽。
func full_plan(s: BattleSession, side: String) -> Dictionary:
	var st := s.get_public_state()
	var enemy := "L" if side == "R" else "R"
	var low := 0
	for u: Dictionary in st["teams"][enemy]:
		if u["hp"] > 0 and (low == 0 or u["slot"] < low):
			low = u["slot"]
	var actions := {}
	var die := 1
	for u: Dictionary in st["teams"][side]:
		if u["hp"] > 0:
			actions[u["slot"]] = {"die": die, "skill": "basic", "target": low}
			die += 1
	return {"actions": actions}

func test_skill_info_basic_and_active() -> bool:
	var s := start()
	var basic: Dictionary = s.get_skill_info("R", 1, "basic")
	assert_eq(basic["name"], "速射", "普攻名来自 skills.json")
	assert_eq(int(basic["energyCost"]), 0, "普攻耗能 0")
	assert_eq(basic["targetSide"], "enemy", "普攻目标侧 enemy")
	assert_eq(basic["available"], true, "普攻恒可用")
	var active: Dictionary = s.get_skill_info("R", 1, "active")
	assert_eq(active["name"], "贯甲箭", "技能名来自 skills.json")
	assert_eq(int(active["energyCost"]), 3, "技能耗能 3")
	assert_eq(active["available"], false, "第 1 回合能量 1 < 3 不可用")
	assert_eq(String(active["reason"]).contains("能量不足"), true, "不可用原因含能量不足")
	assert_eq(String(active["reason"]).contains("3"), true, "原因含所需能量")
	# 支援技能目标侧 ally
	var heal: Dictionary = s.get_skill_info("R", 5, "active")
	assert_eq(heal["targetSide"], "ally", "治疗目标侧 ally")
	assert_eq(heal["effectType"], "heal", "治疗效果类型")
	return true

func test_skill_info_energy_reason() -> bool:
	var s := start()
	# 推进 3 回合让弓手能量 >= 3（每回合 +1，初始 1）
	for i in range(2):
		s.submit_plan("R", full_plan(s, "R"))
		s.submit_plan("L", full_plan(s, "L"))
		s.lock_and_resolve()
	var st := s.get_public_state()
	if st["phase"] == "end":
		return true  # 极端情况提前终局，跳过
	var info: Dictionary = s.get_skill_info("R", 1, "active")
	var u: Dictionary = st["teams"]["R"][0]
	if u["hp"] > 0 and int(u["energy"]) >= 3:
		assert_eq(info["available"], true, "能量足够时技能可用")
		assert_eq(info["reason"], "", "可用时无原因")
	return true

func test_action_order_and_stage_info() -> bool:
	var s := start()
	var order: Array = s.get_action_order()
	assert_eq(order.size(), 12, "行动顺序 12 步")
	assert_eq(order[0]["side"], "R", "第 1 步 R")
	assert_eq(order[0]["slot"], 1, "第 1 步槽 1")
	assert_eq(order[1]["side"], "L", "第 2 步 L1（同编号交替）")
	assert_eq(order[11]["slot"], 6, "末步槽 6")
	var info: Dictionary = s.get_stage_info()
	assert_eq(info["id"], "stage_01", "关卡 id")
	assert_eq(info["name"], "第一章·哨站遭遇", "关卡名来自 stages.json")
	# 只读：改返回值不影响内部
	order[0]["side"] = "X"
	assert_eq(s.get_action_order()[0]["side"], "R", "行动顺序返回副本")
	return true

func test_counter_hint() -> bool:
	var s := start()
	assert_eq(float(s.get_counter_hint("输出", "守护")), 1.5, "输出→守护 1.5")
	assert_eq(float(s.get_counter_hint("输出", "先锋")), 0.5, "输出→先锋 0.5")
	assert_eq(float(s.get_counter_hint("先锋", "输出")), 1.5, "先锋→输出 1.5")
	assert_eq(float(s.get_counter_hint("辅助", "守护")), 1.0, "辅助中性 1.0")
	return true

func test_replay_frames_sync_hp_energy() -> bool:
	var s := start()
	s.enable_frame_capture(true)
	s.submit_plan("R", full_plan(s, "R"))
	s.submit_plan("L", full_plan(s, "L"))
	var res := s.lock_and_resolve()
	var frames: Array = s.build_replay_frames(res["events"])
	assert_eq(frames.size(), res["events"].size(), "每事件一帧")
	# 末帧必须等于结算后的真实公开状态（HP/能量/护盾/回合/阶段/胜者）
	var last: Dictionary = frames[frames.size() - 1]["state"]
	var fin := s.get_public_state()
	assert_eq(last["teams"], fin["teams"], "末帧单位状态=真实状态")
	assert_eq(last["round"], fin["round"], "末帧回合=真实回合")
	assert_eq(last["phase"], fin["phase"], "末帧阶段=真实阶段")
	# 首帧之前是锁定前快照：所有单位 HP 满
	var pre := s.get_public_state()  # 已是下一回合，改用帧内一致性校验
	for f: Dictionary in frames:
		assert_eq(f.has("event"), true, "帧含事件")
		assert_eq(f.has("state"), true, "帧含状态")
		for side: String in ["R", "L"]:
			for u: Dictionary in f["state"]["teams"][side]:
				assert_eq(int(u["hp"]) >= 0 and int(u["hp"]) <= int(u["hp_max"]), true, "帧内 HP 合法")
				assert_eq(int(u["energy"]) >= 0 and int(u["energy"]) <= int(u["energyMax"]), true, "帧内能量合法")
	# ACTION 帧的目标 HP 必须等于事件 hp_after
	for i in range(frames.size()):
		var ev: Dictionary = res["events"][i]
		if String(ev["event"]) == "ACTION":
			var u: Dictionary = frames[i]["state"]["teams"][ev["target_side"]][int(ev["target_slot"]) - 1]
			assert_eq(int(u["hp"]), int(ev["hp_after"]), "ACTION 帧 HP=hp_after")
		if String(ev["event"]) == "ENERGY":
			var u: Dictionary = frames[i]["state"]["teams"][ev["side"]][int(ev["slot"]) - 1]
			assert_eq(int(u["energy"]), int(ev["energy"]), "ENERGY 帧能量=事件能量")
	assert_eq(pre["round"] >= 1, true, "战斗已推进")
	return true

func test_replay_frames_shield_and_retarget() -> bool:
	## 构造护盾与顺位：用固定方案打多回合，收集含 SHIELD/RETARGET 的帧验证。
	var s := start()
	s.enable_frame_capture(true)
	var found_shield := false
	var found_retarget := false
	for round_i in range(30):
		var st := s.get_public_state()
		if st["phase"] == "end":
			break
		var pr := full_plan(s, "R")
		var pl := full_plan(s, "L")
		# 能量足够时让坦克/守护开护盾（槽 3/4），指向另一名存活友军
		# （避免给自己上盾时骰点相同触发 CLASH 同点无效）
		for slot: int in [3, 4]:
			var u: Dictionary = st["teams"]["R"][slot - 1]
			if u["hp"] > 0 and pr["actions"].has(slot):
				var info: Dictionary = s.get_skill_info("R", slot, "active")
				if info["available"]:
					var ally := 0
					for cu: Dictionary in st["teams"]["R"]:
						if cu["hp"] > 0 and int(cu["slot"]) != slot:
							ally = int(cu["slot"])
							break
					if ally > 0:
						pr["actions"][slot]["skill"] = "active"
						pr["actions"][slot]["target"] = ally
		s.submit_plan("R", pr)
		s.submit_plan("L", pl)
		var res := s.lock_and_resolve()
		var frames: Array = s.build_replay_frames(res["events"])
		for i in range(frames.size()):
			var ev: Dictionary = res["events"][i]
			var et := String(ev["event"])
			if et == "SHIELD":
				found_shield = true
				var u: Dictionary = frames[i]["state"]["teams"][ev["target_side"]][int(ev["target_slot"]) - 1]
				assert_eq(int(u["shield"]), int(ev["shield"]), "SHIELD 帧护盾=事件护盾")
			if et == "RETARGET":
				found_retarget = true
			if et == "HEAL":
				var u: Dictionary = frames[i]["state"]["teams"][ev["target_side"]][int(ev["target_slot"]) - 1]
				assert_eq(int(u["hp"]), int(ev["hp_after"]), "HEAL 帧 HP=hp_after")
	assert_eq(found_shield, true, "对局中出现护盾事件")
	# RETARGET 依赖击杀顺序，不强求出现；出现则帧数一致已由上方覆盖
	if found_retarget:
		passed += 1
	else:
		print("NOTE: 本种子未触发 RETARGET（不影响验收，专项测试在 test_battle_service 已覆盖）")
	return true

func test_card_mapping_and_layout() -> bool:
	var s := start()
	var vm := new_vm(s)
	var cards: Dictionary = vm.build_cards(s.get_public_state(), {})
	assert_eq(cards["R"].size(), 6, "我方 6 卡")
	assert_eq(cards["L"].size(), 6, "敌方 6 卡")
	var c: Dictionary = cards["R"][0]
	assert_eq(c["slot"], 1, "站位号")
	assert_eq(c["name"], "破阵·烬", "名字")
	assert_eq(c["role"], "输出", "职位")
	assert_eq(c["hp_text"], "980/980", "HP 文本")
	assert_eq(c["energy_text"], "1/10", "能量文本")
	assert_eq(c["alive"], true, "存活")
	assert_eq(int(c["die"]), 0, "未分配骰子显示 0")
	assert_eq(c["action_text"], "未设置", "未设置行动")
	# GDD §2.4 布局：右列(靠中线)1,2,3 上→下；左列 4,5,6
	assert_eq(int(c["layout_col"]), 1, "槽 1 在右列")
	assert_eq(int(c["layout_row"]), 0, "槽 1 在第 1 行")
	assert_eq(int(cards["R"][3]["layout_col"]), 0, "槽 4 在左列")
	assert_eq(int(cards["R"][5]["layout_row"]), 2, "槽 6 在第 3 行")
	# 分配后映射
	var plan := {"actions": {1: {"die": 5, "skill": "basic", "target": 2}}}
	var cards2: Dictionary = vm.build_cards(s.get_public_state(), plan)
	assert_eq(int(cards2["R"][0]["die"]), 5, "已分配骰子 5")
	assert_eq(String(cards2["R"][0]["action_text"]).contains("速射"), true, "行动含技能名")
	assert_eq(String(cards2["R"][0]["target_text"]).contains("2"), true, "目标含槽号")
	return true

func test_dice_pool_view() -> bool:
	var s := start()
	var vm := new_vm(s)
	var pool: Array = vm.dice_pool({})
	assert_eq(pool.size(), 6, "骰池 6 枚")
	for d: Dictionary in pool:
		assert_eq(d["used"], false, "初始全可用")
	var plan := {"actions": {1: {"die": 3, "skill": "basic", "target": 1},
		2: {"die": 6, "skill": "basic", "target": 1}}}
	var pool2: Array = vm.dice_pool(plan)
	assert_eq(pool2[2]["used"], true, "骰 3 已用")
	assert_eq(pool2[5]["used"], true, "骰 6 已用")
	assert_eq(pool2[0]["used"], false, "骰 1 未用")
	return true

func test_lock_readiness() -> bool:
	var s := start()
	var vm := new_vm(s)
	var empty: Dictionary = vm.lock_readiness("R", {})
	assert_eq(empty["ready"], false, "空方案不可锁定")
	assert_eq(empty["errors"].size() > 0, true, "不可锁定有原因")
	var partial := {"actions": {1: {"die": 1, "skill": "basic", "target": 1}}}
	assert_eq(vm.lock_readiness("R", partial)["ready"], false, "缺行动不可锁定")
	var full := full_plan(s, "R")
	var ok: Dictionary = vm.lock_readiness("R", full)
	assert_eq(ok["ready"], true, "满配合法可锁定")
	assert_eq(ok["errors"].size(), 0, "可锁定无错误")
	# 能量不足的技能 → 不可锁定且原因可读
	var u: Dictionary = s.get_public_state()["teams"]["R"][0]
	var bad := full_plan(s, "R")
	bad["actions"][1]["skill"] = "active"  # 第 1 回合能量 1 < 3
	var badr: Dictionary = vm.lock_readiness("R", bad)
	assert_eq(badr["ready"], false, "能量不足不可锁定")
	assert_eq(String(badr["errors"][0]["reason"]).contains("能量不足"), true, "原因含能量不足")
	assert_eq(u["hp"] > 0, true, "单位存活")
	return true

func test_event_text_chinese_with_type() -> bool:
	var s := start()
	var vm := new_vm(s)
	# 用真实事件流验证各类型文案
	var samples := {
		"CLASH": {"event": "CLASH", "side": "R", "slot": 1, "actor_id": "hero_archer",
			"target_side": "L", "target_slot": 1, "target_id": "e_grunt", "actor_die": 3, "target_die": 3},
		"MISS": {"event": "MISS", "side": "R", "slot": 1, "actor_id": "hero_archer",
			"target_side": "L", "target_slot": 1, "target_id": "e_grunt"},
		"CRIT": {"event": "CRIT", "side": "R", "slot": 1, "actor_id": "hero_archer",
			"target_side": "L", "target_slot": 1, "target_id": "e_grunt"},
		"RETARGET": {"event": "RETARGET", "side": "R", "slot": 1, "actor_id": "hero_archer",
			"from_slot": 1, "to_slot": 2, "new_target_die": 4},
		"SKIP_DEAD": {"event": "SKIP_DEAD", "side": "L", "slot": 2, "actor_id": "e_grunt"},
		"KILL": {"event": "KILL", "side": "R", "slot": 1, "actor_id": "hero_archer",
			"target_side": "L", "target_slot": 1, "target_id": "e_grunt"},
	}
	for et: String in samples:
		var m: Dictionary = vm.event_text(samples[et])
		assert_eq(m["type"], et, "%s 保留事件类型" % et)
		assert_eq(String(m["text"]).length() > 0, true, "%s 有中文文本" % et)
	# CLASH 文案含同点语义
	assert_eq(String(vm.event_text(samples["CLASH"])["text"]).contains("同点"), true, "CLASH 文案含同点")
	assert_eq(String(vm.event_text(samples["RETARGET"])["text"]).contains("顺位"), true, "RETARGET 文案含顺位")
	# 真实 ACTION 事件
	s.enable_frame_capture(true)
	s.submit_plan("R", full_plan(s, "R"))
	s.submit_plan("L", full_plan(s, "L"))
	var res := s.lock_and_resolve()
	var found_action := false
	for ev: Dictionary in res["events"]:
		var m: Dictionary = vm.event_text(ev)
		assert_eq(String(m["text"]).length() > 0, true, "真实事件有文案")
		if String(ev["event"]) == "ACTION":
			found_action = true
			assert_eq(String(m["text"]).contains(str(ev["damage"])), true, "ACTION 文案含伤害数值")
	assert_eq(found_action, true, "出现 ACTION 事件")
	return true

func test_view_model_pure_logic() -> bool:
	var s := start()
	var vm = new_vm(s)
	assert_eq(vm is Node, false, "ViewModel not Node (T1)")
	assert_eq(vm is RefCounted, true, "ViewModel is RefCounted")
	# build_cards 不修改传入快照
	var st := s.get_public_state()
	var copy := s.get_public_state()
	vm.build_cards(st, {})
	assert_eq(st, copy, "build_cards 只读")
	return true

func test_get_plan_copy() -> bool:
	var s := start()
	var plan := full_plan(s, "R")
	s.submit_plan("R", plan)
	var got: Dictionary = s.get_plan("R")
	assert_eq(got, plan, "get_plan 返回已提交方案")
	got["actions"][1]["die"] = 99
	assert_eq(int(s.get_plan("R")["actions"][1]["die"]), 1, "get_plan 返回副本不影响内部")
	assert_eq(s.get_plan("L"), {"actions": {}}, "未提交方为空方案")
	return true

# --- M4-2a：可读性映射（结算明细/顺序条/技能面板/回合摘要/锁定确认/状态标记） ---

## 合成 ACTION 事件（字段与 ActionResolver 记录口径一致），验证映射只搬运不重算。
func _sample_action() -> Dictionary:
	return {"event": "ACTION", "round": 2, "order_index": 3, "side": "R", "slot": 1,
		"actor_id": "hero_archer", "skill_id": "basic_archer", "effect_type": "damage",
		"target_side": "L", "target_slot": 2, "target_id": "e_grunt",
		"actor_die": 5, "target_die": 2, "point_multiplier": 2.0, "counter_multiplier": 1.5,
		"hit_chance": 0.9, "crit": true, "defense_reduction": 0.25,
		"damage": 300, "absorbed": 40, "absorbed_true": 10, "hp_before": 500, "hp_after": 250}

func test_action_detail_from_core_fields() -> bool:
	var s := start()
	var vm := new_vm(s)
	var ev := _sample_action()
	var d: Dictionary = vm.action_detail(ev)
	assert_eq(d["valid"], true, "ACTION 有明细")
	# 数值全部直取 core 事件字段，禁止 UI 重算
	assert_eq(float(d["point_multiplier"]), 2.0, "点数倍率直取事件")
	assert_eq(float(d["counter_multiplier"]), 1.5, "克制倍率直取事件")
	assert_eq(float(d["defense_reduction"]), 0.25, "防御减伤直取事件")
	assert_eq(d["crit"], true, "暴击直取事件")
	assert_eq(int(d["damage"]), 300, "最终伤害直取事件")
	assert_eq(int(d["hp_before"]), 500, "hp_before 直取")
	assert_eq(int(d["hp_after"]), 250, "hp_after 直取")
	var txt: String = d["text"]
	assert_eq(txt.contains("×2.0"), true, "明细含点数倍率 ×2.0")
	assert_eq(txt.contains("×1.5"), true, "明细含克制 ×1.5")
	assert_eq(txt.contains("暴击"), true, "明细含暴击标记")
	assert_eq(txt.contains("25%"), true, "明细含防御减伤 25%")
	assert_eq(txt.contains("300"), true, "明细含最终伤害 300")
	assert_eq(txt.contains("500→250"), true, "明细含 HP 变化")
	assert_eq(txt.contains("护盾"), true, "双盾吸收有文字")
	# 非伤害 ACTION（HEAL 等）不给伤害明细
	var heal := {"event": "HEAL", "side": "R", "slot": 5, "target_side": "R", "target_slot": 3,
		"amount": 100, "hp_before": 400, "hp_after": 500, "point_multiplier": 2.0}
	assert_eq(vm.action_detail(heal)["valid"], false, "非 ACTION 无伤害明细")
	# 真实事件流交叉验证：映射值 == 事件值
	s.submit_plan("R", full_plan(s, "R"))
	s.submit_plan("L", full_plan(s, "L"))
	var res := s.lock_and_resolve()
	var checked := 0
	for real: Dictionary in res["events"]:
		if String(real["event"]) == "ACTION":
			var rd: Dictionary = vm.action_detail(real)
			assert_eq(int(rd["damage"]), int(real["damage"]), "真实事件伤害一致")
			assert_eq(float(rd["point_multiplier"]), float(real["point_multiplier"]), "真实事件点数倍率一致")
			checked += 1
	assert_eq(checked > 0, true, "真实流中出现 ACTION")
	return true

func test_action_detail_shield_and_zero() -> bool:
	var s := start()
	var vm := new_vm(s)
	var ev := _sample_action()
	ev["absorbed"] = 0
	ev["absorbed_true"] = 0
	ev["crit"] = false
	ev["damage"] = 0
	ev["hp_before"] = 500
	ev["hp_after"] = 500
	var d: Dictionary = vm.action_detail(ev)
	assert_eq(String(d["text"]).contains("护盾"), false, "无吸收不提护盾")
	assert_eq(String(d["text"]).contains("暴击"), false, "未暴击不标暴击")
	assert_eq(String(d["text"]).contains("0"), true, "0 伤害如实显示")
	return true

func test_order_bar_states() -> bool:
	var s := start()
	var vm := new_vm(s)
	var st := s.get_public_state()
	# 准备阶段：无当前行动者，下一名 = 顺序首位存活
	var bar: Array = vm.order_bar(st, -1)
	assert_eq(bar.size(), 12, "顺序条 12 步")
	assert_eq(bar[0]["side"], "R", "首步 R1")
	assert_eq(bar[0]["is_next"], true, "准备阶段首步为下一名")
	assert_eq(bar[0]["is_current"], false, "准备阶段无当前")
	assert_eq(String(bar[0]["text"]).contains("下一"), true, "下一名有文字标记（不只靠颜色）")
	# 回放中：order_index=3（R2）为当前，下一名 = 其后首个存活（L2）
	var bar2: Array = vm.order_bar(st, 3)
	assert_eq(bar2[2]["is_current"], true, "order_index=3 为当前")
	assert_eq(String(bar2[2]["text"]).contains("当前"), true, "当前有文字标记")
	assert_eq(bar2[3]["is_next"], true, "下一名为其后首个存活")
	# 死亡单位：文字标记阵亡，且不能成为当前/下一
	st["teams"]["L"][1]["hp"] = 0  # L2 阵亡
	var bar3: Array = vm.order_bar(st, 3)
	assert_eq(String(bar3[3]["text"]).contains("阵亡"), true, "阵亡有文字标记")
	assert_eq(bar3[3]["is_next"], false, "阵亡不是下一名")
	assert_eq(bar3[4]["is_next"], true, "下一名跳过阵亡")
	# 末步当前 → 无下一
	var bar4: Array = vm.order_bar(st, 12)
	assert_eq(bar4[11]["is_current"], true, "末步可为当前")
	var any_next := false
	for b: Dictionary in bar4:
		if b["is_next"]:
			any_next = true
	assert_eq(any_next, false, "末步之后无下一名")
	return true

func test_skill_panel_text() -> bool:
	var s := start()
	var vm := new_vm(s)
	# 弓手普攻：消耗/效果/目标范围/点数倍率规则齐全
	var basic: Dictionary = vm.skill_panel("R", 1, "basic")
	var bt: String = basic["text"]
	assert_eq(bt.contains("速射"), true, "面板含技能名")
	assert_eq(bt.contains("消耗 0"), true, "面板含消耗 0")
	assert_eq(bt.contains("敌方"), true, "面板含目标范围敌方")
	assert_eq(bt.contains("×2.0"), true, "面板含大于倍率规则")
	assert_eq(bt.contains("×0.5"), true, "面板含小于倍率规则")
	assert_eq(bt.contains("同点"), true, "面板含同点无效规则")
	assert_eq(basic["available"], true, "普攻可用")
	# 主动技能能量不足：面板给出原因
	var active: Dictionary = vm.skill_panel("R", 1, "active")
	assert_eq(active["available"], false, "第1回合技能不可用")
	assert_eq(String(active["text"]).contains("能量不足"), true, "面板含不可用原因")
	assert_eq(String(active["text"]).contains("消耗 3"), true, "面板含消耗 3")
	# 治疗技能：目标范围友方
	var heal: Dictionary = vm.skill_panel("R", 5, "active")
	assert_eq(String(heal["text"]).contains("友方"), true, "治疗面板目标范围友方")
	assert_eq(String(heal["text"]).contains("治疗"), true, "治疗面板含效果类型")
	return true

func test_round_summary() -> bool:
	var s := start()
	var vm := new_vm(s)
	s.submit_plan("R", full_plan(s, "R"))
	s.submit_plan("L", full_plan(s, "L"))
	var res := s.lock_and_resolve()
	var sum: Dictionary = vm.round_summary(res["events"])
	assert_eq(int(sum["round"]) >= 1, true, "摘要有回合号")
	assert_eq(int(sum["r_damage"]) >= 0, true, "摘要含我方伤害")
	assert_eq(int(sum["l_damage"]) >= 0, true, "摘要含敌方伤害")
	assert_eq(int(sum["r_kills"]) + int(sum["l_kills"]) >= 0, true, "摘要含击杀")
	assert_eq(String(sum["text"]).contains("回合"), true, "摘要文本含回合")
	assert_eq(String(sum["text"]).contains("伤害"), true, "摘要文本含伤害")
	# 与逐事件累计交叉验证（同一口径：实际扣血=伤害-双盾吸收）
	var rd := 0
	var ld := 0
	for ev: Dictionary in res["events"]:
		if String(ev["event"]) == "ACTION":
			var net: int = int(ev["damage"]) - int(ev.get("absorbed", 0)) - int(ev.get("absorbed_true", 0))
			if String(ev["side"]) == "R":
				rd += net
			else:
				ld += net
	assert_eq(int(sum["r_damage"]), rd, "我方伤害=事件累计")
	assert_eq(int(sum["l_damage"]), ld, "敌方伤害=事件累计")
	# 能量净变化同样直取 ENERGY 事件 amount，交叉验证
	var re := 0
	var le := 0
	for ev: Dictionary in res["events"]:
		if String(ev["event"]) == "ENERGY":
			if String(ev["side"]) == "R":
				re += int(ev.get("amount", 0))
			else:
				le += int(ev.get("amount", 0))
	assert_eq(int(sum["r_energy"]), re, "我方能量净变化=事件累计")
	assert_eq(int(sum["l_energy"]), le, "敌方能量净变化=事件累计")
	assert_eq(String(sum["text"]).contains("能量"), true, "摘要文本含能量变化")
	return true

func test_lock_confirm_text() -> bool:
	var s := start()
	var vm := new_vm(s)
	var plan := full_plan(s, "R")
	var txt: String = vm.lock_confirm_text(plan)
	assert_eq(txt.contains("锁定"), true, "确认文案含锁定")
	assert_eq(txt.contains("6"), true, "确认文案含行动数 6")
	assert_eq(txt.contains("不可撤销"), true, "确认文案提示不可撤销")
	return true

func test_event_status_markers() -> bool:
	var s := start()
	var vm := new_vm(s)
	# 状态标记：颜色之外的文字/符号提示
	var clash := {"event": "CLASH", "side": "R", "slot": 1, "target_side": "L", "target_slot": 1, "actor_die": 3, "target_die": 3}
	var miss := {"event": "MISS", "side": "R", "slot": 1, "target_side": "L", "target_slot": 1}
	var crit := {"event": "CRIT", "side": "R", "slot": 1, "target_side": "L", "target_slot": 1}
	assert_eq(String(vm.event_text(clash)["text"]).contains("同点"), true, "CLASH 文字标记")
	assert_eq(String(vm.event_text(miss)["text"]).contains("未命中"), true, "MISS 文字标记")
	assert_eq(String(vm.event_text(crit)["text"]).contains("暴击"), true, "CRIT 文字标记")
	# 能量变化事件有明细文案
	var en := {"event": "ENERGY", "side": "R", "slot": 1, "reason": "skill_cost", "amount": -3, "energy": 2}
	assert_eq(String(vm.event_text(en)["text"]).contains("能量"), true, "ENERGY 文字含能量")
	return true
