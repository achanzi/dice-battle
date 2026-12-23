extends RefCounted
class_name BattleState

## M2-1：战斗状态。双方英雄、HP、护盾、骰子、目标、能量、回合、阶段。
## 纯逻辑：不继承 Node、不访问场景树；数值全部来自 DataRepository / RulesConfig。
## 外部（UI/AI）不得直接持有/修改本对象，只能经 BattleSession 门面。

var config: Dictionary = {}
var round: int = 0
var phase: String = "setup"  # setup / prepare / resolve / end
var winner: String = ""      # "R" / "L" / "DRAW" / ""
var stage_id: String = ""
var teams: Dictionary = {}   # {"R": Array[Dictionary], "L": Array[Dictionary]}，索引 0 = 槽位 1
var plans: Dictionary = {}   # {"R": {slot:int -> action}, "L": {...}}，锁定前提交

func _init(rules_config: Dictionary = {}) -> void:
	config = rules_config

func init_battle(p_stage_id: String, hero_defs: Array, enemy_defs: Array, difficulty: Dictionary) -> void:
	stage_id = p_stage_id
	round = 1
	phase = "prepare"
	winner = ""
	plans = {}
	teams = {
		"R": _make_units(hero_defs, {}),
		"L": _make_units(enemy_defs, difficulty),
	}
	grant_round_start_energy()

func _make_units(defs: Array, difficulty: Dictionary) -> Array:
	var units: Array = []
	var hp_mult: float = difficulty.get("hp_mult", 1.0)
	var atk_mult: float = difficulty.get("atk_mult", 1.0)
	var energy_cfg: Dictionary = config.get("energy", {})
	for i in range(defs.size()):
		var d: Dictionary = defs[i]
		var hp := int(round(d["hp"] * hp_mult))
		units.append({
			"id": d["id"], "name": d["name"], "role": d["role"],
			"slot": i + 1,
			"hp": hp, "hp_max": hp,
			"atk": int(round(d["atk"] * atk_mult)),
			"pDef": d["pDef"], "mDef": d["mDef"],
			"critRate": d["critRate"], "critDamage": d["critDamage"],
			"hitRate": d["hitRate"], "dodgeRate": d["dodgeRate"],
			"energy": int(energy_cfg.get("initial", 0)),
			"energyMax": int(d.get("energyMax", energy_cfg.get("max", 10))),
			"basicSkillId": d["basicSkillId"], "skillId": d["skillId"],
			"die": 0, "shield": 0, "shield_turns": 0,
			"true_shield": 0, "true_shield_turns": 0,  # D-NUM-02：真实护盾（吸收一切伤害）
			"mods": [],  # [{stat, mod_percent, turns}]
		})
	return units

func unit(side: String, slot: int) -> Dictionary:
	return teams[side][slot - 1]

func is_alive(u: Dictionary) -> bool:
	return u["hp"] > 0

func alive_count(side: String) -> int:
	var n := 0
	for u: Dictionary in teams[side]:
		if is_alive(u):
			n += 1
	return n

func total_hp_percent(side: String) -> float:
	# CFG.battle.total_hp_percent_mode = sum_current_over_sum_max（GAP-3 默认口径）
	var cur := 0.0
	var maxv := 0.0
	for u: Dictionary in teams[side]:
		cur += u["hp"]
		maxv += u["hp_max"]
	return cur / maxv if maxv > 0 else 0.0

func effective_atk(u: Dictionary) -> float:
	var v: float = u["atk"]
	for m: Dictionary in u["mods"]:
		if m["stat"] == "atk":
			v *= (1.0 + m["mod_percent"])
	return maxf(v, 0.0)

func grant_round_start_energy() -> void:
	var per_turn: int = int(config.get("energy", {}).get("per_turn", 1))
	for side: String in teams:
		for u: Dictionary in teams[side]:
			if is_alive(u):
				u["energy"] = mini(u["energy"] + per_turn, u["energyMax"])

func add_energy(u: Dictionary, amount: int) -> int:
	var before: int = u["energy"]
	u["energy"] = clampi(before + amount, 0, u["energyMax"])
	return u["energy"] - before

func tick_end_of_round() -> void:
	## 护盾与增益/减益持续回合递减（在回合结束时）。
	for side: String in teams:
		for u: Dictionary in teams[side]:
			if u["shield_turns"] > 0:
				u["shield_turns"] -= 1
				if u["shield_turns"] <= 0:
					u["shield"] = 0
			if u.get("true_shield_turns", 0) > 0:
				u["true_shield_turns"] -= 1
				if u["true_shield_turns"] <= 0:
					u["true_shield"] = 0
			var kept: Array = []
			for m: Dictionary in u["mods"]:
				m["turns"] -= 1
				if m["turns"] > 0:
					kept.append(m)
			u["mods"] = kept

func public_snapshot() -> Dictionary:
	## 深拷贝快照：外部修改不影响内部状态。
	return {
		"stage_id": stage_id,
		"round": round,
		"phase": phase,
		"winner": winner,
		"teams": teams.duplicate(true),
	}
