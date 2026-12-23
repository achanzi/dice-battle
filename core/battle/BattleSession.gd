extends RefCounted
class_name BattleSession

## M2-1：单场战斗会话门面。UI/AI 唯一操作入口：
##   get_public_state() 深拷贝快照；submit_plan(side, plan) 校验并提交；
##   lock_and_resolve() 双方锁定 → 顺序结算 → 回合推进/胜负 → 返回事件流。
## BattleState 为内部私有对象，外部拿不到引用。
## M2-3a 只读扩展（UI 用，不含任何规则计算）：
##   validate_plan / get_skill_info / get_action_order / get_stage_info /
##   get_counter_hint / get_plan / enable_frame_capture + build_replay_frames。

## 可选帧捕获日志：每条事件记录时附带真实状态快照（深拷贝）。
## 回放帧直接取捕获快照，零规则重算；默认关闭，不影响模拟性能。
class FrameCaptureLog extends BattleLog:
	var frames: Array = []
	var state_ref: BattleState
	var enabled: bool = false
	func record(event: StringName, data: Dictionary = {}) -> void:
		super(event, data)
		if enabled and state_ref != null:
			frames.append(state_ref.public_snapshot())

var _state: BattleState
var _turn: TurnManager
var _resolver: ActionResolver
var _skills_by_id: Dictionary
var _rng: SeededRng
var _log := FrameCaptureLog.new()
var _stage_name: String = ""
var _counter: RoleCounter

func _init(rules_config: Dictionary, skills_by_id: Dictionary, stage_id: String,
		hero_defs: Array, enemy_defs: Array, difficulty: Dictionary, seed_value: int) -> void:
	_skills_by_id = skills_by_id
	_state = BattleState.new(rules_config)
	_state.init_battle(stage_id, hero_defs, enemy_defs, difficulty)
	_turn = TurnManager.new(rules_config)
	_resolver = ActionResolver.new(rules_config)
	_counter = RoleCounter.new(rules_config)
	_rng = SeededRng.new(seed_value)
	_log.state_ref = _state
	for st: Dictionary in DataRepository.load_table("stages")["stages"]:
		if st["id"] == stage_id:
			_stage_name = st["name"]
	_log.record(&"BATTLE_START", {"round": 1, "stage_id": stage_id, "seed": seed_value})

func get_public_state() -> Dictionary:
	return _state.public_snapshot()

## 校验方案但不提交（M2-3a：锁定就绪判定复用与 submit_plan 完全相同的规则）。
func validate_plan(side: String, plan: Dictionary) -> Dictionary:
	if _state.phase == "end":
		return _reject(side, "战斗已结束")
	if _state.phase != "prepare":
		return _reject(side, "当前阶段不可提交方案")
	if not ["R", "L"].has(side):
		return _reject(side, "非法阵营")
	var actions: Dictionary = plan.get("actions", {})
	var errors: Array = []
	var seen_dice := {}
	# 每名存活英雄恰好 1 个行动；死亡英雄不得有行动
	for slot in range(1, 7):
		var u := _state.unit(side, slot)
		if not _state.is_alive(u):
			if actions.has(slot):
				errors.append({"id": u["id"], "reason": "死亡英雄不得提交行动"})
			continue
		if not actions.has(slot):
			errors.append({"id": u["id"], "reason": "缺少行动"})
			continue
		var a: Dictionary = actions[slot]
		var die: int = int(a.get("die", 0))
		if die < 1 or die > 6:
			errors.append({"id": u["id"], "reason": "骰点非法: %d" % die})
		elif seen_dice.has(die):
			errors.append({"id": u["id"], "reason": "骰子 %d 重复分配" % die})
		else:
			seen_dice[die] = true
		var skill_kind: String = a.get("skill", "")
		if not ["basic", "active"].has(skill_kind):
			errors.append({"id": u["id"], "reason": "行动类型非法: %s" % skill_kind})
			continue
		var skill_id: String = u["basicSkillId"] if skill_kind == "basic" else u["skillId"]
		var skill: Dictionary = _skills_by_id[skill_id]
		if skill_kind == "active" and u["energy"] < int(skill["energyCost"]):
			errors.append({"id": u["id"], "reason": "能量不足: %d < %d" % [u["energy"], skill["energyCost"]]})
		var target_slot: int = int(a.get("target", 0))
		if target_slot < 1 or target_slot > 6:
			errors.append({"id": u["id"], "reason": "目标槽位非法: %d" % target_slot})
			continue
		var target_side: String = ("L" if side == "R" else "R") if skill["targetSide"] == "enemy" else side
		if not _state.is_alive(_state.unit(target_side, target_slot)):
			errors.append({"id": u["id"], "reason": "目标已死亡: %s%d" % [target_side, target_slot]})
	if not errors.is_empty():
		return {"ok": false, "errors": errors}
	return {"ok": true, "errors": []}

func submit_plan(side: String, plan: Dictionary) -> Dictionary:
	var v := validate_plan(side, plan)
	if not v["ok"]:
		return v
	# 归一化存储（int 键）
	var normalized := {}
	var actions: Dictionary = plan.get("actions", {})
	for slot: int in actions:
		var a: Dictionary = actions[slot]
		normalized[int(slot)] = {"die": int(a["die"]), "skill": a["skill"], "target": int(a["target"])}
	_state.plans[side] = normalized
	return {"ok": true, "errors": []}

## M2-3a 只读接口 ----------------------------------------------------------

## 技能元数据 + 当前可用性（能量不足给出中文原因）。不含任何数值计算。
func get_skill_info(side: String, slot: int, kind: String) -> Dictionary:
	var u := _state.unit(side, slot)
	var skill_id: String = u["basicSkillId"] if kind == "basic" else u["skillId"]
	var skill: Dictionary = _skills_by_id[skill_id]
	var info := {
		"id": skill_id, "name": skill["name"], "kind": kind,
		"effectType": skill["effectType"], "targetSide": skill["targetSide"],
		"energyCost": int(skill["energyCost"]), "duration": int(skill["duration"]),
		"available": true, "reason": "",
	}
	if not _state.is_alive(u):
		info["available"] = false
		info["reason"] = "英雄已阵亡"
	elif kind == "active" and int(u["energy"]) < int(skill["energyCost"]):
		info["available"] = false
		info["reason"] = "能量不足：需 %d，现有 %d" % [skill["energyCost"], u["energy"]]
	return info

## 全局行动顺序副本（R1→L1→…，来自 TurnManager，view 不自行排序）。
func get_action_order() -> Array:
	return _turn.action_order()

func get_stage_info() -> Dictionary:
	return {"id": _state.stage_id, "name": _stage_name}

## 职位克制倍率（委托 RoleCounter，view 不查表）。
func get_counter_hint(attacker_role: String, defender_role: String) -> float:
	return _counter.multiplier(attacker_role, defender_role)

## 已提交方案的只读副本；未提交返回空方案。
func get_plan(side: String) -> Dictionary:
	if not _state.plans.has(side):
		return {"actions": {}}
	return {"actions": _state.plans[side].duplicate(true)}

## 开启/关闭事件帧捕获（UI 会话开启；模拟默认关闭零开销）。
func enable_frame_capture(on: bool) -> void:
	_log.enabled = on
	if not on:
		_log.frames.clear()

## 把一次 lock_and_resolve 返回的事件流映射为逐条回放帧。
## 帧状态直接取事件记录时刻捕获的真实快照（零规则重算、零漂移）。
## 需先 enable_frame_capture(true)；未捕获时返回空数组。
func build_replay_frames(events: Array) -> Array:
	if events.is_empty() or _log.frames.is_empty():
		return []
	# 捕获开启前记录的事件（如 BATTLE_START）无帧；用固定偏移对齐。
	var offset := _log.entries.size() - _log.frames.size()
	var mark := _log.entries.size() - events.size()
	var out: Array = []
	for i in range(events.size()):
		var fi := mark + i - offset
		if fi < 0 or fi >= _log.frames.size():
			return []
		out.append({"event": events[i], "state": _log.frames[fi].duplicate(true)})
	return out

func lock_and_resolve() -> Dictionary:
	if _state.phase == "end":
		return {"ok": false, "errors": [{"id": _state.stage_id, "reason": "战斗已结束"}]}
	if not (_state.plans.has("R") and _state.plans.has("L")):
		return {"ok": false, "errors": [{"id": _state.stage_id, "reason": "双方方案未全部提交"}]}
	_state.phase = "resolve"
	# 揭示骰子
	for side: String in ["R", "L"]:
		for slot: int in _state.plans[side]:
			_state.unit(side, slot)["die"] = _state.plans[side][slot]["die"]
	_log.record(&"LOCK", {"round": _state.round})
	var mark := _log.entries.size()
	_resolver.resolve_round(_state, _turn.action_order(), _skills_by_id, _rng, _log)
	if _state.phase != "end":
		_state.tick_end_of_round()
		var winner := _turn.check_victory(_state)
		if winner != "":
			_state.phase = "end"
			_state.winner = winner
			_log.record(&"BATTLE_END", {"round": _state.round, "winner": winner, "reason": "round_cap"})
		else:
			_state.round += 1
			_state.plans = {}
			_state.grant_round_start_energy()
			_state.phase = "prepare"
			_log.record(&"ROUND_START", {"round": _state.round})
	var events := _log.entries.slice(mark)
	return {"ok": true, "events": events, "phase": _state.phase, "winner": _state.winner}

func get_full_log() -> Array:
	return _log.entries.duplicate(true)

func _reject(id: String, reason: String) -> Dictionary:
	return {"ok": false, "errors": [{"id": id, "reason": reason}]}
