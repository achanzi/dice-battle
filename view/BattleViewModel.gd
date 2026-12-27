extends RefCounted
class_name BattleViewModel

## M2-3a：战斗视图模型。纯逻辑（T1：不继承 Node、不访问场景树），
## 只做「公开快照 / 服务只读接口 → 显示数据与中文文案」的映射。
## 不计算伤害、克制、能量、顺位——全部委托 BattleSession（core 规则唯一来源）。

var _session: BattleSession

func _init(session: BattleSession) -> void:
	_session = session

## 英雄卡片显示数据。plan 为当前编辑中的方案 {"actions": {slot: {...}}}。
## 返回 {"R": [6 卡], "L": [6 卡]}，卡内含 GDD §2.4 布局坐标。
func build_cards(state: Dictionary, plan: Dictionary) -> Dictionary:
	var actions: Dictionary = plan.get("actions", {})
	var out := {}
	for side: String in ["R", "L"]:
		var cards: Array = []
		for u: Dictionary in state["teams"][side]:
			var slot: int = int(u["slot"])
			var card := {
				"side": side, "slot": slot, "id": u["id"], "name": u["name"],
				"role": u["role"], "alive": int(u["hp"]) > 0,
				"hp": int(u["hp"]), "hp_max": int(u["hp_max"]),
				"hp_text": "%d/%d" % [u["hp"], u["hp_max"]],
				"hp_ratio": float(u["hp"]) / float(u["hp_max"]) if u["hp_max"] > 0 else 0.0,
				"energy": int(u["energy"]), "energy_max": int(u["energyMax"]),
				"energy_text": "%d/%d" % [u["energy"], u["energyMax"]],
				"shield": int(u["shield"]),
				"true_shield": int(u.get("true_shield", 0)),
				"die": int(u["die"]),
				"action_text": "未设置", "target_text": "",
				# GDD §2.4：右列(靠中线)上→下 1,2,3；左列(靠外)上→下 4,5,6
				"layout_col": 1 if slot <= 3 else 0,
				"layout_row": (slot - 1) % 3,
			}
			if side == "R" and actions.has(slot):
				var a: Dictionary = actions[slot]
				card["die"] = int(a["die"])
				var info: Dictionary = _session.get_skill_info("R", slot, a["skill"])
				card["action_text"] = String(info["name"])
				var t_side := "L" if info["targetSide"] == "enemy" else "R"
				card["target_text"] = "%s%d" % [t_side, int(a["target"])]
				card["target_side"] = t_side
				card["target_slot"] = int(a["target"])
				card["skill_kind"] = a["skill"]
			cards.append(card)
		out[side] = cards
	return out

## 骰子池显示态：[{value, used}]，used 由当前方案推导。
func dice_pool(plan: Dictionary) -> Array:
	var used := {}
	for slot: int in plan.get("actions", {}):
		used[int(plan["actions"][slot]["die"])] = true
	var out: Array = []
	for d in RulesConfig.load_from()["dice"]["pool"]:
		var v := int(d)
		out.append({"value": v, "used": used.has(v)})
	return out

## 锁定就绪判定：委托 service 的 validate_plan（与提交校验同一套规则）。
func lock_readiness(side: String, plan: Dictionary) -> Dictionary:
	var v: Dictionary = _session.validate_plan(side, plan)
	return {"ready": v["ok"], "errors": v["errors"]}

## 事件 → {type, text}。保留 CLASH/MISS/CRIT/RETARGET 等类型标签 + 中文可读句。
func event_text(ev: Dictionary) -> Dictionary:
	var et := String(ev.get("event", ""))
	return {"type": et, "text": _text_for(et, ev)}

func _actor_label(ev: Dictionary) -> String:
	var side := String(ev.get("side", ""))
	var side_cn := "我方" if side == "R" else "敌方"
	return "%s%d号" % [side_cn, int(ev.get("slot", 0))]

func _target_label(ev: Dictionary) -> String:
	var side := String(ev.get("target_side", ""))
	var side_cn := "我方" if side == "R" else "敌方"
	return "%s%d号" % [side_cn, int(ev.get("target_slot", 0))]

func _text_for(et: String, ev: Dictionary) -> String:
	match et:
		"BATTLE_START":
			return "战斗开始（%s，种子 %s）" % [ev.get("stage_id", ""), ev.get("seed", "")]
		"LOCK":
			return "第 %s 回合：双方锁定方案，揭示骰子" % ev.get("round", "?")
		"ROUND_START":
			return "第 %s 回合开始：全员能量 +1" % ev.get("round", "?")
		"SKIP_DEAD":
			return "%s 已阵亡，跳过行动" % _actor_label(ev)
		"CLASH":
			return "%s 与 %s 同点（%s=%s），行动无效 [CLASH]" % [
				_actor_label(ev), _target_label(ev), ev.get("actor_die", "?"), ev.get("target_die", "?")]
		"MISS":
			return "%s 攻击 %s 未命中 [MISS]" % [_actor_label(ev), _target_label(ev)]
		"CRIT":
			return "%s 对 %s 暴击！[CRIT]" % [_actor_label(ev), _target_label(ev)]
		"RETARGET":
			return "%s 原目标已阵亡，顺位到 %s 号（新骰点 %s）[RETARGET]" % [
				_actor_label(ev), ev.get("to_slot", "?"), ev.get("new_target_die", "?")]
		"INVALID":
			var reason := String(ev.get("reason", ""))
			if reason == "no_alive_target":
				return "%s 无可攻击目标，行动无效" % _actor_label(ev)
			if reason == "ally_target_dead":
				return "%s 的友方目标已阵亡，行动无效" % _actor_label(ev)
			return "%s 行动无效（%s）" % [_actor_label(ev), reason]
		"ACTION":
			var absorbed := int(ev.get("absorbed", 0))
			var absorbed_true := int(ev.get("absorbed_true", 0))
			var shield_note := ""
			if absorbed > 0 and absorbed_true > 0:
				shield_note = "（护盾吸收 %d + 真实护盾 %d）" % [absorbed, absorbed_true]
			elif absorbed > 0:
				shield_note = "（护盾吸收 %d）" % absorbed
			elif absorbed_true > 0:
				shield_note = "（真实护盾吸收 %d）" % absorbed_true
			return "%s 对 %s 造成 %s 点伤害%s，HP %s→%s" % [
				_actor_label(ev), _target_label(ev), ev.get("damage", 0), shield_note,
				ev.get("hp_before", "?"), ev.get("hp_after", "?")]
		"KILL":
			return "%s 被 %s 击杀！" % [_target_label(ev), _actor_label(ev)]
		"HEAL":
			return "%s 治疗 %s，回复 %s 点，HP %s→%s" % [
				_actor_label(ev), _target_label(ev), ev.get("amount", 0),
				ev.get("hp_before", "?"), ev.get("hp_after", "?")]
		"SHIELD":
			var shield_label := "真实护盾" if String(ev.get("shield_type", "normal")) == "true" else "护盾"
			return "%s 为 %s 施加 %s 点%s（持续 %s 回合）" % [
				_actor_label(ev), _target_label(ev), ev.get("amount", 0), shield_label, ev.get("duration", "?")]
		"BUFF", "DEBUFF":
			var verb := "增益" if et == "BUFF" else "减益"
			return "%s 对 %s 施加%s：%s %s%%（%s 回合）" % [
				_actor_label(ev), _target_label(ev), verb, ev.get("stat", "?"),
				_format_percent(ev.get("mod_percent", 0)), ev.get("duration", "?")]
		"ENERGY":
			var reason := String(ev.get("reason", ""))
			if reason == "skill_cost":
				return "%s 消耗 %d 点能量施放技能（剩余 %s）" % [
					_actor_label(ev), -int(ev.get("amount", 0)), ev.get("energy", "?")]
			if reason == "kill_bonus":
				return "%s 击杀奖励：能量 +%d（现有 %s）" % [
					_actor_label(ev), ev.get("amount", 0), ev.get("energy", "?")]
			return "%s 能量变化 %s（现有 %s）" % [_actor_label(ev), ev.get("amount", "?"), ev.get("energy", "?")]
		"BATTLE_END":
			var w := String(ev.get("winner", ""))
			var w_cn := "我方胜利" if w == "R" else ("敌方胜利" if w == "L" else "平局")
			return "战斗结束：%s" % w_cn
	return "%s：%s" % [et, str(ev)]

func _format_percent(v) -> String:
	return String.num(float(v) * 100.0, 0)

# --- M4-2a：可读性映射（全部搬运 core 事件/只读接口，不重算任何公式） ---------

## ACTION 结算明细：点数倍率/克制/暴击/防御减伤/最终伤害/HP 变化/双盾吸收。
## 所有数值直取事件字段（ActionResolver 记录口径），UI 禁止重复计算公式。
func action_detail(ev: Dictionary) -> Dictionary:
	if String(ev.get("event", "")) != "ACTION":
		return {"valid": false, "text": ""}
	var parts: Array = []
	parts.append("点数×%.1f" % float(ev.get("point_multiplier", 1.0)))
	parts.append("克制×%.1f" % float(ev.get("counter_multiplier", 1.0)))
	if bool(ev.get("crit", false)):
		parts.append("暴击!")
	var def_pct := float(ev.get("defense_reduction", 0.0)) * 100.0
	parts.append("防御减伤%s%%" % String.num(def_pct, 0))
	var absorbed := int(ev.get("absorbed", 0))
	var absorbed_true := int(ev.get("absorbed_true", 0))
	if absorbed > 0 and absorbed_true > 0:
		parts.append("护盾吸收%d+真实盾%d" % [absorbed, absorbed_true])
	elif absorbed > 0:
		parts.append("护盾吸收%d" % absorbed)
	elif absorbed_true > 0:
		parts.append("真实盾吸收%d" % absorbed_true)
	parts.append("最终伤害%d" % int(ev.get("damage", 0)))
	parts.append("HP %s→%s" % [ev.get("hp_before", "?"), ev.get("hp_after", "?")])
	return {
		"valid": true,
		"point_multiplier": float(ev.get("point_multiplier", 1.0)),
		"counter_multiplier": float(ev.get("counter_multiplier", 1.0)),
		"crit": bool(ev.get("crit", false)),
		"defense_reduction": float(ev.get("defense_reduction", 0.0)),
		"damage": int(ev.get("damage", 0)),
		"absorbed": absorbed, "absorbed_true": absorbed_true,
		"hp_before": int(ev.get("hp_before", 0)), "hp_after": int(ev.get("hp_after", 0)),
		"text": " | ".join(parts),
	}

## 行动顺序条：12 步显示数据。current_index = 正在播放事件的 order_index（-1=准备阶段）。
## 当前/下一/阵亡全部带文字标记（颜色不作唯一提示）。
func order_bar(state: Dictionary, current_index: int) -> Array:
	var order: Array = _session.get_action_order()
	var out: Array = []
	var next_found := false
	for step: Dictionary in order:
		var side: String = step["side"]
		var slot: int = int(step["slot"])
		var idx: int = int(step["order_index"])
		var u: Dictionary = state["teams"][side][slot - 1]
		var alive := int(u["hp"]) > 0
		var is_current := alive and idx == current_index
		var is_next := false
		if alive and not next_found and idx > current_index:
			is_next = true
			next_found = true
		var mark := ""
		if not alive:
			mark = "（阵亡）"
		elif is_current:
			mark = "▶当前"
		elif is_next:
			mark = "→下一"
		out.append({"side": side, "slot": slot, "order_index": idx,
			"name": u["name"], "alive": alive,
			"is_current": is_current, "is_next": is_next,
			"text": "%s%d %s%s" % [side, slot, u["name"], mark]})
	return out

## 技能说明面板：消耗/效果/目标范围/点数倍率规则/不可用原因。
## 元数据来自 get_skill_info（service 只读接口）；倍率规则文案来自 rules_config（冻结值）。
func skill_panel(side: String, slot: int, kind: String) -> Dictionary:
	var info: Dictionary = _session.get_skill_info(side, slot, kind)
	var cfg := RulesConfig.load_from()
	var dmg: Dictionary = cfg.get("damage", {})
	var m_greater: float = float(dmg.get("point_multiplier_greater", 2.0))
	var m_less: float = float(dmg.get("point_multiplier_less", 0.5))
	var effect_cn: String = {"damage": "伤害", "heal": "治疗", "shield": "护盾", "buff": "增益", "debuff": "减益"}.get(String(info["effectType"]), String(info["effectType"]))
	var target_cn := "敌方单体" if info["targetSide"] == "enemy" else "友方单体"
	var lines: Array = []
	lines.append("[b]%s[/b]（%s）" % [info["name"], "普攻" if kind == "basic" else "技能"])
	lines.append("消耗 %d 能量 | 效果：%s | 目标：%s" % [int(info["energyCost"]), effect_cn, target_cn])
	if int(info["duration"]) > 0:
		lines.append("持续 %d 回合" % int(info["duration"]))
	lines.append("点数规则：大于×%.1f / 小于×%.1f / 同点无效" % [m_greater, m_less])
	if not info["available"]:
		lines.append("[不可用] %s" % info["reason"])
	return {"available": info["available"], "reason": info["reason"], "text": "\n".join(lines)}

## 回合结束摘要：从本回合事件流累计（与 sim_analysis 同口径：实际扣血=伤害-双盾吸收）。
func round_summary(events: Array) -> Dictionary:
	var round_no := 0
	var r_damage := 0
	var l_damage := 0
	var r_kills := 0
	var l_kills := 0
	var r_deaths := 0
	var l_deaths := 0
	var r_energy := 0
	var l_energy := 0
	for ev: Dictionary in events:
		var et := String(ev.get("event", ""))
		if round_no == 0:
			round_no = int(ev.get("round", 0))
		if et == "ENERGY":
			# 能量净变化直取 ENERGY 事件的 amount（含技能耗能与击杀奖励），UI 不重算
			if String(ev.get("side", "")) == "R":
				r_energy += int(ev.get("amount", 0))
			else:
				l_energy += int(ev.get("amount", 0))
		if et == "ACTION":
			var net: int = int(ev.get("damage", 0)) - int(ev.get("absorbed", 0)) - int(ev.get("absorbed_true", 0))
			if String(ev.get("side", "")) == "R":
				r_damage += net
			else:
				l_damage += net
		elif et == "KILL":
			if String(ev.get("side", "")) == "R":
				r_kills += 1
				l_deaths += 1
			else:
				l_kills += 1
				r_deaths += 1
	var text := "第 %d 回合摘要：我方伤害 %d / 击杀 %d / 减员 %d / 能量%+d；敌方伤害 %d / 击杀 %d / 减员 %d / 能量%+d" % [
		round_no, r_damage, r_kills, r_deaths, r_energy, l_damage, l_kills, l_deaths, l_energy]
	return {"round": round_no, "r_damage": r_damage, "l_damage": l_damage,
		"r_kills": r_kills, "l_kills": l_kills, "r_deaths": r_deaths, "l_deaths": l_deaths,
		"r_energy": r_energy, "l_energy": l_energy, "text": text}

## 锁定前确认文案：行动数 + 不可撤销提示。
func lock_confirm_text(plan: Dictionary) -> String:
	var n: int = (plan.get("actions", {}) as Dictionary).size()
	return "确认锁定本回合？%d 名英雄将按方案行动，锁定后不可撤销。" % n
