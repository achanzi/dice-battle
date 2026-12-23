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
