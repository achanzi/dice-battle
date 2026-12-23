extends RefCounted
class_name TurnManager

## M2-1：回合管理。全局顺序 interleave_by_slot：R1→L1→R2→L2…（CFG.turn，Q2 开关）。
## 胜负：全灭 → 30 回合上限按存活人数 → 总 HP 百分比 → DRAW（GAP-3）。

var config: Dictionary = {}

func _init(rules_config: Dictionary = {}) -> void:
	config = rules_config

func action_order() -> Array:
	## 返回 [{side, slot, order_index}]，order_index 1..12。
	var slots: Array = config.get("turn", {}).get("order_slots", [])
	var order: Array = []
	for i in range(slots.size()):
		var token: String = slots[i]
		order.append({
			"side": token.substr(0, 1),
			"slot": int(token.substr(1)),
			"order_index": i + 1,
		})
	return order

func check_victory(state: BattleState) -> String:
	## 返回 ""（未分胜负）/ "R" / "L" / "DRAW"。
	var r_alive := state.alive_count("R")
	var l_alive := state.alive_count("L")
	if r_alive == 0 and l_alive == 0:
		return "DRAW"
	if l_alive == 0:
		return "R"
	if r_alive == 0:
		return "L"
	var max_rounds: int = int(config.get("battle", {}).get("max_rounds", 30))
	if state.round >= max_rounds:
		if r_alive != l_alive:
			return "R" if r_alive > l_alive else "L"
		var r_pct := state.total_hp_percent("R")
		var l_pct := state.total_hp_percent("L")
		if not is_equal_approx(r_pct, l_pct):
			return "R" if r_pct > l_pct else "L"
		return config.get("battle", {}).get("final_draw", "DRAW")
	return ""
