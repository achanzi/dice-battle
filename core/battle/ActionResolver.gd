extends RefCounted
class_name ActionResolver

## M2-1：行动结算。按 order_index 1..12 依次结算（A8）；行动者死亡跳过 SKIP_DEAD；
## 敌方目标死亡按站位 1→6 顺位（不回绕，GAP-1），RETARGET 后用新目标骰点重比较（A9/Q3）；
## 伤害走 DamageCalculator（A1–A7/A10–A12）；非伤害效果吃点数倍率、同点无效（Q4）；
## 能量：技能消耗、击杀 +1（A13）。事件写入 BattleLog。

var config: Dictionary = {}
var _calc: DamageCalculator

func _init(rules_config: Dictionary = {}) -> void:
	config = rules_config
	_calc = DamageCalculator.new(config)

func resolve_round(state: BattleState, order: Array, skills_by_id: Dictionary,
		rng: Object, log: BattleLog) -> void:
	for step: Dictionary in order:
		if state.phase == "end":
			return
		var side: String = step["side"]
		var slot: int = step["slot"]
		var actor: Dictionary = state.unit(side, slot)
		var base := {"round": state.round, "order_index": step["order_index"],
			"side": side, "slot": slot, "actor_id": actor["id"]}
		if not state.is_alive(actor):
			log.record(&"SKIP_DEAD", base)
			continue
		var action: Dictionary = state.plans[side][slot]
		var skill_id: String = actor["basicSkillId"] if action["skill"] == "basic" else actor["skillId"]
		var skill: Dictionary = skills_by_id[skill_id]
		var target_side: String = _opposite(side) if skill["targetSide"] == "enemy" else side
		var target_slot: int = action["target"]
		# 技能能量消耗（提交时已校验，结算时再扣）
		if skill["energyCost"] > 0:
			var spent: int = -state.add_energy(actor, -int(skill["energyCost"]))
			var ev := base.duplicate()
			ev.merge({"reason": "skill_cost", "amount": -spent, "energy": actor["energy"], "skill_id": skill_id})
			log.record(&"ENERGY", ev)
		# 目标死亡处理
		var target: Dictionary = state.unit(target_side, target_slot)
		if not state.is_alive(target):
			if skill["targetSide"] == "enemy":
				var new_slot := _retarget_slot(state, target_side, target_slot)
				if new_slot == 0:
					var ev := base.duplicate()
					ev.merge({"reason": "no_alive_target"})
					log.record(&"INVALID", ev)
					continue
				var ev := base.duplicate()
				ev.merge({"from_slot": target_slot, "to_slot": new_slot,
					"new_target_die": state.unit(target_side, new_slot)["die"]})
				log.record(&"RETARGET", ev)
				target_slot = new_slot
				target = state.unit(target_side, target_slot)
			else:
				# GAP-5：友方目标死亡不顺位，行动无效
				var ev := base.duplicate()
				ev.merge({"reason": "ally_target_dead"})
				log.record(&"INVALID", ev)
				continue
		_resolve_action(state, actor, base, skill, skill_id, target_side, target, rng, log)
		# 每次行动后检查全灭
		var tm := TurnManager.new(config)
		var w := tm.check_victory(state)
		if w != "" and (state.alive_count("R") == 0 or state.alive_count("L") == 0):
			state.phase = "end"
			state.winner = w
			log.record(&"BATTLE_END", {"round": state.round, "winner": w, "reason": "annihilation"})
			return

func _resolve_action(state: BattleState, actor: Dictionary, base: Dictionary,
		skill: Dictionary, skill_id: String, target_side: String, target: Dictionary,
		rng: Object, log: BattleLog) -> void:
	var actor_die: int = actor["die"]
	var target_die: int = target["die"]
	var ev := base.duplicate()
	ev.merge({"skill_id": skill_id, "effect_type": skill["effectType"],
		"target_side": target_side, "target_slot": target["slot"],
		"target_id": target["id"], "actor_die": actor_die, "target_die": target_die})
	# 同点最先短路：伤害与技能效果全部无效（A1/Q4）
	if actor_die == target_die:
		log.record(&"CLASH", ev)
		return
	var m_d := _calc.point_multiplier(actor_die, target_die)
	ev["point_multiplier"] = m_d
	if skill["effectType"] == "damage":
		var r := _calc.resolve_damage(
			state.effective_atk(actor) * float(skill["basePower"]),
			actor_die, target_die, actor["role"], target["role"],
			skill["damageType"], actor, target, rng)
		ev.merge({"counter_multiplier": r["counter_multiplier"], "hit_chance": r["hit_chance"],
			"crit": r["crit"], "defense_reduction": r["defense_reduction"]})
		if not r["hit"]:
			log.record(&"MISS", ev)
			return
		if r["crit"]:
			log.record(&"CRIT", ev)
		var damage: int = r["final_damage"]
		# 双护盾吸收（MVP_RULES §2.6 / D-NUM-02）：
		# 物理/法术先耗普通盾、溢出耗真实盾；真实伤害跳过普通盾、仅真实盾吸收
		var absorbed := 0
		var absorbed_true := 0
		var ignores_normal: bool = config.get("damage", {}).get("true_damage_ignores_normal_shield", true)
		if not (skill["damageType"] == "true" and ignores_normal):
			absorbed = mini(int(target["shield"]), damage)
			target["shield"] -= absorbed
			damage -= absorbed
		absorbed_true = mini(int(target.get("true_shield", 0)), damage)
		target["true_shield"] = int(target.get("true_shield", 0)) - absorbed_true
		damage -= absorbed_true
		var hp_before: int = target["hp"]
		target["hp"] = maxi(hp_before - damage, 0)
		ev.merge({"damage": r["final_damage"], "absorbed": absorbed,
			"absorbed_true": absorbed_true,
			"hp_before": hp_before, "hp_after": target["hp"]})
		log.record(&"ACTION", ev)
		if hp_before > 0 and target["hp"] == 0:
			var kill_ev := base.duplicate()
			kill_ev.merge({"target_side": target_side, "target_slot": target["slot"], "target_id": target["id"]})
			log.record(&"KILL", kill_ev)
			var bonus: int = int(config.get("energy", {}).get("kill_bonus", 1))
			var gained := state.add_energy(actor, bonus)
			var en_ev := base.duplicate()
			en_ev.merge({"reason": "kill_bonus", "amount": gained, "energy": actor["energy"]})
			log.record(&"ENERGY", en_ev)
	else:
		# 非伤害效果：基础效果 × M_d（Q4 默认），不判命中/暴击/防御（Q8）
		var amount := int(floorf(float(skill["basePower"]) * m_d))
		match skill["effectType"]:
			"heal":
				var before: int = target["hp"]
				target["hp"] = mini(before + amount, target["hp_max"])
				ev.merge({"amount": target["hp"] - before, "hp_before": before, "hp_after": target["hp"]})
				log.record(&"HEAL", ev)
			"shield":
				# shieldType 缺省 normal；真实盾施加值打折（CFG.shield.true_shield_power_scale）
				var shield_type: String = skill.get("shieldType", "normal")
				if shield_type == "true":
					var scale: float = float(config.get("shield", {}).get("true_shield_power_scale", 0.6))
					amount = int(floorf(float(amount) * scale))
					target["true_shield"] = int(target.get("true_shield", 0)) + amount
					target["true_shield_turns"] = maxi(int(target.get("true_shield_turns", 0)), int(skill["duration"]))
					ev.merge({"amount": amount, "shield_type": "true",
						"true_shield": target["true_shield"], "duration": skill["duration"]})
				else:
					target["shield"] += amount
					target["shield_turns"] = maxi(target["shield_turns"], int(skill["duration"]))
					ev.merge({"amount": amount, "shield_type": "normal",
						"shield": target["shield"], "duration": skill["duration"]})
				log.record(&"SHIELD", ev)
			"buff", "debuff":
				target["mods"].append({"stat": skill["stat"],
					"mod_percent": float(skill["modPercent"]) * m_d,
					"turns": int(skill["duration"])})
				ev.merge({"stat": skill["stat"], "mod_percent": float(skill["modPercent"]) * m_d,
					"duration": skill["duration"]})
				log.record(&"BUFF" if skill["effectType"] == "buff" else &"DEBUFF", ev)

func _retarget_slot(state: BattleState, side: String, from_slot: int) -> int:
	## GAP-1：从原槽位 +1 升序找存活，不回绕；无则 0。
	for slot in range(from_slot + 1, 7):
		if state.is_alive(state.unit(side, slot)):
			return slot
	return 0

func _opposite(side: String) -> String:
	return "L" if side == "R" else "R"
