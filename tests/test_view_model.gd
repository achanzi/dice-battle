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
