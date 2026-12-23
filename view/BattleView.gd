extends Control

## M2-3a：最小可玩战斗视图（1280×720，Control/Container 布局）。
## 只消费 BattleSession / BattleViewModel 的只读输出，不计算伤害/克制/能量/顺位。
## 交互：点击骰子→点击我方英雄分配；点击英雄→选普攻/技能→点击目标卡片；
## 锁定前 AI(exhaustive) 基于公开快照提交；锁定后逐条播放事件并同步 HP/能量。

signal back_to_select
signal next_stage_requested(stage_id: String)
signal battle_won(stage_id: String, stars: int)

const PLAYER_SIDE := "R"
const AI_SIDE := "L"
const SEED_BASE := 20261223
const SPEED_INTERVAL := {"slow": 0.8, "normal": 0.35, "fast": 0.1}

# 由 GameRoot 注入（M2-4）；独立运行时默认第1关
var stage_id: String = "stage_01"
var replay_speed: String = "normal"
var best_stars: int = 0
var _stage_id: String = "stage_01"

var _svc: BattleService
var _session: BattleSession
var _vm: BattleViewModel
var _ai: AIController
var _rng: SeededRng
var _seed: int = SEED_BASE

# 编辑态
var _plan := {"actions": {}}          # 玩家当前方案
var _selected_die: int = 0            # 手中选中的骰子（0=无）
var _selected_slot: int = 0           # 当前操作的我方英雄槽（0=无）
var _undo_stack: Array = []           # 方案快照栈（撤销）

# 回放态
var _frames: Array = []
var _frame_index: int = 0
var _phase: String = "prepare"        # prepare / replay / end
var _autoplay: bool = false           # 自动逐条播放中
var _auto_timer: float = 0.0
var _result_saved: bool = false       # 本场胜利只发一次信号

# 节点引用
var _round_label: Label
var _phase_label: Label
var _stage_label: Label
var _order_box: VBoxContainer
var _team_grids := {}                 # side -> GridContainer
var _card_buttons := {}               # "R1" -> Button
var _dice_buttons := {}               # die -> Button
var _detail_label: RichTextLabel
var _skill_basic_btn: Button
var _skill_active_btn: Button
var _undo_btn: Button
var _clear_btn: Button
var _auto_btn: Button
var _lock_btn: Button
var _next_btn: Button
var _playall_btn: Button
var _log_text: RichTextLabel
var _result_panel: PanelContainer
var _result_label: Label
var _restart_btn: Button
var _next_stage_btn: Button
var _back_btn: Button
var _hint_label: Label
var _top_back_btn: Button

func _ready() -> void:
	_stage_id = stage_id
	_svc = BattleService.new()
	_build_ui()
	_restart()

func _restart() -> void:
	_seed += 1
	_autoplay = false
	_result_saved = false
	var r: Dictionary = _svc.start_stage(_stage_id, _seed)
	if not r["ok"]:
		push_error("BattleView: start_stage 失败 %s" % str(r["errors"]))
		return
	_session = r["session"]
	_session.enable_frame_capture(true)
	_vm = BattleViewModel.new(_session)
	var cfg := RulesConfig.load_from()
	cfg["ai"] = DataRepository.load_table("ai")["heuristic"]
	cfg["ai"]["search_mode"] = "exhaustive"
	_ai = AIController.new(cfg)
	_rng = SeededRng.new(_seed * 7 + 3)
	_plan = {"actions": {}}
	_selected_die = 0
	_selected_slot = 0
	_undo_stack.clear()
	_frames = []
	_frame_index = 0
	_phase = "prepare"
	_result_panel.visible = false
	_refresh_all()
	_log_line("战斗开始：%s（种子 %d）。点击骰子再点击我方英雄分配。" % [_session.get_stage_info()["name"], _seed])
	if is_instance_valid(_dice_buttons[1]):
		_dice_buttons[1].grab_focus()

# --- UI 构建 -------------------------------------------------------------

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 4)
	add_child(root)

	# 顶部栏
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	root.add_child(top)
	_stage_label = Label.new()
	_round_label = Label.new()
	_phase_label = Label.new()
	_hint_label = Label.new()
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	top.add_child(_stage_label)
	top.add_child(_round_label)
	top.add_child(_phase_label)
	top.add_child(_hint_label)
	var top_restart := Button.new()
	top_restart.text = "重新开始"
	top_restart.pressed.connect(_restart)
	top.add_child(top_restart)
	_top_back_btn = Button.new()
	_top_back_btn.text = "返回选关"
	_top_back_btn.pressed.connect(func(): back_to_select.emit())
	top.add_child(_top_back_btn)

	# 中部：行动条 + 双方战场
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.size_flags_stretch_ratio = 1.5
	mid.add_theme_constant_override("separation", 8)
	root.add_child(mid)

	var order_panel := VBoxContainer.new()
	order_panel.custom_minimum_size = Vector2(110, 0)
	mid.add_child(order_panel)
	var order_title := Label.new()
	order_title.text = "行动顺序"
	order_panel.add_child(order_title)
	var order_scroll := ScrollContainer.new()
	order_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	order_panel.add_child(order_scroll)
	_order_box = VBoxContainer.new()
	order_scroll.add_child(_order_box)

	for side: String in ["L", "R"]:
		var team_panel := VBoxContainer.new()
		team_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mid.add_child(team_panel)
		var team_title := Label.new()
		team_title.text = "敌方（L）" if side == "L" else "我方（R）"
		team_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		team_panel.add_child(team_title)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 6)
		team_panel.add_child(grid)
		_team_grids[side] = grid
		_build_cards(side, grid)

	# 底部：骰子池 + 详情 + 操作
	var bottom := HBoxContainer.new()
	bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom.size_flags_stretch_ratio = 1.2
	bottom.add_theme_constant_override("separation", 12)
	root.add_child(bottom)

	var dice_panel := VBoxContainer.new()
	bottom.add_child(dice_panel)
	var dice_title := Label.new()
	dice_title.text = "骰子池"
	dice_panel.add_child(dice_title)
	var dice_row := HBoxContainer.new()
	dice_row.add_theme_constant_override("separation", 4)
	dice_panel.add_child(dice_row)
	for d in range(1, 7):
		var b := Button.new()
		b.text = str(d)
		b.custom_minimum_size = Vector2(44, 44)
		b.toggle_mode = true
		b.pressed.connect(_on_die_pressed.bind(d))
		dice_row.add_child(b)
		_dice_buttons[d] = b

	var detail_panel := VBoxContainer.new()
	detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(detail_panel)
	_detail_label = RichTextLabel.new()
	_detail_label.custom_minimum_size = Vector2(0, 72)
	_detail_label.bbcode_enabled = true
	_detail_label.fit_content = true
	detail_panel.add_child(_detail_label)
	var skill_row := HBoxContainer.new()
	skill_row.add_theme_constant_override("separation", 6)
	detail_panel.add_child(skill_row)
	_skill_basic_btn = Button.new()
	_skill_basic_btn.text = "普攻"
	_skill_basic_btn.toggle_mode = true
	_skill_basic_btn.pressed.connect(_on_skill_kind.bind("basic"))
	skill_row.add_child(_skill_basic_btn)
	_skill_active_btn = Button.new()
	_skill_active_btn.text = "技能"
	_skill_active_btn.toggle_mode = true
	_skill_active_btn.pressed.connect(_on_skill_kind.bind("active"))
	skill_row.add_child(_skill_active_btn)

	var ops := VBoxContainer.new()
	ops.add_theme_constant_override("separation", 4)
	bottom.add_child(ops)
	_undo_btn = Button.new()
	_undo_btn.text = "撤销"
	_undo_btn.pressed.connect(_on_undo)
	ops.add_child(_undo_btn)
	_clear_btn = Button.new()
	_clear_btn.text = "清空"
	_clear_btn.pressed.connect(_on_clear)
	ops.add_child(_clear_btn)
	_auto_btn = Button.new()
	_auto_btn.text = "自动分配(参谋)"
	_auto_btn.pressed.connect(_on_auto)
	ops.add_child(_auto_btn)
	_lock_btn = Button.new()
	_lock_btn.text = "锁定回合"
	_lock_btn.pressed.connect(_on_lock)
	ops.add_child(_lock_btn)
	_next_btn = Button.new()
	_next_btn.text = "下一步"
	_next_btn.pressed.connect(_on_next)
	ops.add_child(_next_btn)
	_playall_btn = Button.new()
	_playall_btn.text = "播放到底"
	_playall_btn.pressed.connect(_on_play_all)
	ops.add_child(_playall_btn)

	# 日志
	_log_text = RichTextLabel.new()
	_log_text.custom_minimum_size = Vector2(0, 110)
	_log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_text.size_flags_stretch_ratio = 1.3
	_log_text.bbcode_enabled = true
	_log_text.scroll_following = true
	root.add_child(_log_text)

	# 结果面板（覆盖层）
	_result_panel = PanelContainer.new()
	_result_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_result_panel.visible = false
	add_child(_result_panel)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	_result_panel.add_child(rv)
	_result_label = Label.new()
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rv.add_child(_result_label)
	_next_stage_btn = Button.new()
	_next_stage_btn.text = "下一关"
	_next_stage_btn.pressed.connect(_on_next_stage)
	rv.add_child(_next_stage_btn)
	_restart_btn = Button.new()
	_restart_btn.text = "再战本关"
	_restart_btn.pressed.connect(_restart)
	rv.add_child(_restart_btn)
	_back_btn = Button.new()
	_back_btn.text = "返回选关"
	_back_btn.pressed.connect(func(): back_to_select.emit())
	rv.add_child(_back_btn)

func _build_cards(side: String, grid: GridContainer) -> void:
	# GridContainer 按行填充：每行 [左列(4/5/6), 右列(1/2/3)]，
	# 使靠中线列=1,2,3（GDD §2.4）。敌方在左半区、我方在右半区。
	for row in range(3):
		for col in range(2):
			var slot := (row + 1) if col == 1 else (row + 4)
			var b := Button.new()
			b.custom_minimum_size = Vector2(210, 92)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.size_flags_vertical = Control.SIZE_EXPAND_FILL
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			b.clip_text = false
			b.pressed.connect(_on_card_pressed.bind(side, slot))
			grid.add_child(b)
			_card_buttons["%s%d" % [side, slot]] = b

# --- 刷新 ----------------------------------------------------------------

func _refresh_all() -> void:
	var st := _session.get_public_state()
	_stage_label.text = _session.get_stage_info()["name"]
	_round_label.text = "第 %d 回合" % st["round"]
	_phase_label.text = "阶段：%s" % {"prepare": "准备", "replay": "结算播放", "end": "结束"}.get(_phase, _phase)
	_refresh_cards(st)
	_refresh_dice()
	_refresh_order(st)
	_refresh_detail()
	_refresh_buttons()

func _refresh_cards(st: Dictionary) -> void:
	var cards: Dictionary = _vm.build_cards(st, _plan)
	# 集火计数：统计我方每个目标被多少英雄指向
	var focus := {}
	for slot: int in _plan["actions"]:
		var a: Dictionary = _plan["actions"][slot]
		var info: Dictionary = _session.get_skill_info("R", slot, a["skill"])
		var t_side := "L" if info["targetSide"] == "enemy" else "R"
		var key := "%s%d" % [t_side, int(a["target"])]
		focus[key] = int(focus.get(key, 0)) + 1
	for side: String in ["R", "L"]:
		for c: Dictionary in cards[side]:
			var key := "%s%d" % [side, c["slot"]]
			var b: Button = _card_buttons[key]
			var lines: Array = []
			lines.append("[%d] %s · %s" % [c["slot"], c["name"], c["role"]])
			lines.append("HP %s  能量 %s" % [c["hp_text"], c["energy_text"]])
			if c["shield"] > 0:
				lines.append("护盾 %d" % c["shield"])
			if c.get("true_shield", 0) > 0:
				lines.append("真实护盾 %d" % c["true_shield"])
			if side == "R":
				var die_txt := "骰%d" % c["die"] if c["die"] > 0 else "未分配"
				lines.append("%s | %s" % [die_txt, c["action_text"]])
				if c["target_text"] != "":
					lines.append("目标 %s" % c["target_text"])
			else:
				if c["die"] > 0:
					lines.append("骰%d" % c["die"])
			if not c["alive"]:
				lines.append("— 阵亡 —")
			if focus.has(key) and side == "L":
				lines.append("◀ 被集火 ×%d" % focus[key])
			b.text = "\n".join(lines)
			b.disabled = not c["alive"] and _phase == "prepare"
			# 选中/目标高亮
			var is_selected: bool = side == "R" and c["slot"] == _selected_slot
			var is_target := false
			if _selected_slot > 0 and _plan["actions"].has(_selected_slot):
				var a: Dictionary = _plan["actions"][_selected_slot]
				var info: Dictionary = _session.get_skill_info("R", _selected_slot, a["skill"])
				var t_side := "L" if info["targetSide"] == "enemy" else "R"
				is_target = (side == t_side and c["slot"] == int(a["target"]))
			b.modulate = Color(1.0, 0.95, 0.6) if is_selected else (Color(0.7, 1.0, 0.7) if is_target else Color.WHITE)

func _refresh_dice() -> void:
	var pool: Array = _vm.dice_pool(_plan)
	for d: Dictionary in pool:
		var b: Button = _dice_buttons[int(d["value"])]
		b.disabled = d["used"] or _phase != "prepare"
		b.button_pressed = int(d["value"]) == _selected_die

func _refresh_order(st: Dictionary) -> void:
	for child in _order_box.get_children():
		child.queue_free()
	var order: Array = _session.get_action_order()
	for step: Dictionary in order:
		var side: String = step["side"]
		var slot: int = step["slot"]
		var u: Dictionary = st["teams"][side][slot - 1]
		var lbl := Label.new()
		var alive := int(u["hp"]) > 0
		lbl.text = "%s%d %s" % [side, slot, u["name"]]
		lbl.modulate = Color.WHITE if alive else Color(0.5, 0.5, 0.5)
		if _phase == "replay" and _frame_index > 0 and _frame_index <= _frames.size():
			var ev: Dictionary = _frames[_frame_index - 1]["event"]
			if String(ev.get("side", "")) == side and int(ev.get("slot", 0)) == slot:
				lbl.modulate = Color(1.0, 0.9, 0.4)
		_order_box.add_child(lbl)

func _refresh_detail() -> void:
	if _selected_slot == 0:
		_detail_label.text = "点击我方英雄查看详情并选择行动。"
		_skill_basic_btn.disabled = true
		_skill_active_btn.disabled = true
		return
	var st := _session.get_public_state()
	var u: Dictionary = st["teams"]["R"][_selected_slot - 1]
	var basic: Dictionary = _session.get_skill_info("R", _selected_slot, "basic")
	var active: Dictionary = _session.get_skill_info("R", _selected_slot, "active")
	var txt := "[b]%s[/b]（%s） HP %s 能量 %s\n" % [u["name"], u["role"], _fmt_hp(u), _fmt_energy(u)]
	txt += "普攻：%s | 技能：%s（耗能 %d）%s" % [basic["name"], active["name"], active["energyCost"],
		"" if active["available"] else " [" + active["reason"] + "]"]
	# 克制定性提示（数据来自 service，view 不查表）
	if _plan["actions"].has(_selected_slot):
		var a: Dictionary = _plan["actions"][_selected_slot]
		var info: Dictionary = _session.get_skill_info("R", _selected_slot, a["skill"])
		if info["targetSide"] == "enemy":
			var t: Dictionary = st["teams"]["L"][int(a["target"]) - 1]
			var mult: float = _session.get_counter_hint(u["role"], t["role"])
			var hint := "克制 ×%.1f" % mult if mult > 1.0 else ("被克 ×%.1f" % mult if mult < 1.0 else "中性 ×1.0")
			txt += "\n对 %s：%s" % [t["name"], hint]
	_detail_label.text = txt
	_skill_basic_btn.disabled = _phase != "prepare"
	_skill_active_btn.disabled = _phase != "prepare" or not active["available"]
	_skill_active_btn.tooltip_text = active["reason"]
	var kind: String = _plan["actions"][_selected_slot]["skill"] if _plan["actions"].has(_selected_slot) else "basic"
	_skill_basic_btn.button_pressed = kind == "basic"
	_skill_active_btn.button_pressed = kind == "active"

func _fmt_hp(u: Dictionary) -> String:
	return "%d/%d" % [u["hp"], u["hp_max"]]

func _fmt_energy(u: Dictionary) -> String:
	return "%d/%d" % [u["energy"], u["energyMax"]]

func _refresh_buttons() -> void:
	var prep := _phase == "prepare"
	_undo_btn.disabled = not prep or _undo_stack.is_empty()
	_clear_btn.disabled = not prep or _plan["actions"].is_empty()
	_auto_btn.disabled = not prep
	var readiness: Dictionary = _vm.lock_readiness(PLAYER_SIDE, _plan)
	_lock_btn.disabled = not prep or not readiness["ready"]
	if prep and not readiness["ready"]:
		_lock_btn.tooltip_text = _first_error(readiness["errors"])
	else:
		_lock_btn.tooltip_text = ""
	_next_btn.disabled = _phase != "replay" or _autoplay
	_playall_btn.disabled = _phase != "replay"
	_playall_btn.text = "暂停播放" if _autoplay else "自动播放"
	_top_back_btn.disabled = _phase == "replay"
	_hint_label.text = _hint_text()

func _first_error(errors: Array) -> String:
	if errors.is_empty():
		return ""
	return String(errors[0]["reason"])

func _hint_text() -> String:
	match _phase:
		"prepare":
			if _selected_die > 0:
				return "已选骰子 %d：点击我方英雄分配。" % _selected_die
			var readiness: Dictionary = _vm.lock_readiness(PLAYER_SIDE, _plan)
			if not readiness["ready"]:
				return "待完善：%s" % _first_error(readiness["errors"])
			return "方案就绪，可锁定回合。"
		"replay":
			if _autoplay:
				return "自动播放中（%d/%d，%s）：可暂停。" % [_frame_index, _frames.size(), {"slow": "慢速", "normal": "正常", "fast": "快速"}.get(replay_speed, replay_speed)]
			return "结算播放中（%d/%d）：下一步或自动播放。" % [_frame_index, _frames.size()]
		"end":
			return "战斗结束。"
	return ""

# --- 交互 ----------------------------------------------------------------

func _push_undo() -> void:
	_undo_stack.append(_plan.duplicate(true))

func _on_die_pressed(die: int) -> void:
	if _phase != "prepare":
		return
	_selected_die = 0 if _selected_die == die else die
	_refresh_all()

func _on_card_pressed(side: String, slot: int) -> void:
	if _phase != "prepare":
		return
	var st := _session.get_public_state()
	var u: Dictionary = st["teams"][side][slot - 1]
	if int(u["hp"]) <= 0:
		return
	if side == "R":
		if _selected_die > 0:
			_assign_die(slot, _selected_die)
		else:
			_selected_slot = slot
			_refresh_all()
	else:
		# 点击敌方 = 为当前选中英雄设目标
		if _selected_slot > 0:
			_set_target(_selected_slot, slot)

func _assign_die(slot: int, die: int) -> void:
	_push_undo()
	var actions: Dictionary = _plan["actions"]
	# 该骰若已被其他英雄持有，先取回
	for s: int in actions.keys():
		if int(actions[s]["die"]) == die and s != slot:
			actions.erase(s)
	if not actions.has(slot):
		actions[slot] = {"die": die, "skill": "basic", "target": _default_target(slot)}
	else:
		actions[slot]["die"] = die
	_selected_die = 0
	_selected_slot = slot
	_refresh_all()

func _default_target(slot: int) -> int:
	var st := _session.get_public_state()
	var info: Dictionary = _session.get_skill_info("R", slot, "basic")
	var t_side := "L" if info["targetSide"] == "enemy" else "R"
	for u: Dictionary in st["teams"][t_side]:
		if int(u["hp"]) > 0:
			return int(u["slot"])
	return 1

func _set_target(slot: int, target: int) -> void:
	var info_kind: String = _plan["actions"][slot]["skill"] if _plan["actions"].has(slot) else "basic"
	var info: Dictionary = _session.get_skill_info("R", slot, info_kind)
	var expected: String = "L" if info["targetSide"] == "enemy" else "R"
	_push_undo()
	if not _plan["actions"].has(slot):
		_plan["actions"][slot] = {"die": 0, "skill": info_kind, "target": target}
	else:
		_plan["actions"][slot]["target"] = target
	_refresh_all()
	if expected != "L":
		_log_line("提示：该技能目标为友方，请点击我方英雄。")

func _on_skill_kind(kind: String) -> void:
	if _phase != "prepare" or _selected_slot == 0:
		return
	var info: Dictionary = _session.get_skill_info("R", _selected_slot, kind)
	if not info["available"]:
		_log_line("无法选择：%s" % info["reason"])
		_refresh_all()
		return
	_push_undo()
	if not _plan["actions"].has(_selected_slot):
		_plan["actions"][_selected_slot] = {"die": 0, "skill": kind, "target": _default_target_for_kind(_selected_slot, kind)}
	else:
		_plan["actions"][_selected_slot]["skill"] = kind
		_plan["actions"][_selected_slot]["target"] = _default_target_for_kind(_selected_slot, kind)
	_refresh_all()

func _default_target_for_kind(slot: int, kind: String) -> int:
	var st := _session.get_public_state()
	var info: Dictionary = _session.get_skill_info("R", slot, kind)
	var t_side := "L" if info["targetSide"] == "enemy" else "R"
	for u: Dictionary in st["teams"][t_side]:
		if int(u["hp"]) > 0 and int(u["slot"]) != slot:
			return int(u["slot"])
	for u: Dictionary in st["teams"][t_side]:
		if int(u["hp"]) > 0:
			return int(u["slot"])
	return slot

func _on_undo() -> void:
	if _undo_stack.is_empty():
		return
	_plan = _undo_stack.pop_back()
	_refresh_all()

func _on_clear() -> void:
	_push_undo()
	_plan = {"actions": {}}
	_selected_slot = 0
	_selected_die = 0
	_refresh_all()

func _on_auto() -> void:
	## 参谋：用 AIController 基于公开快照生成合法方案供玩家参考/微调。
	_push_undo()
	var st := _session.get_public_state()
	var suggestion: Dictionary = _ai.make_plan(st, PLAYER_SIDE, _rng)
	_plan = suggestion
	_selected_slot = 0
	_selected_die = 0
	_refresh_all()
	_log_line("参谋已给出建议方案，可继续微调后锁定。")

func _on_lock() -> void:
	if _phase != "prepare":
		return
	var readiness: Dictionary = _vm.lock_readiness(PLAYER_SIDE, _plan)
	if not readiness["ready"]:
		_log_line("无法锁定：%s" % _first_error(readiness["errors"]))
		return
	# AI 基于公开快照先提交（不读玩家未锁定方案之外的信息）
	var st := _session.get_public_state()
	var ai_plan: Dictionary = _ai.make_plan(st, AI_SIDE, _rng)
	var ai_sub: Dictionary = _session.submit_plan(AI_SIDE, ai_plan)
	if not ai_sub["ok"]:
		_log_line("AI 方案被拒：%s" % str(ai_sub["errors"]))
		return
	var p_sub: Dictionary = _session.submit_plan(PLAYER_SIDE, _plan)
	if not p_sub["ok"]:
		_log_line("玩家方案被拒：%s" % str(p_sub["errors"]))
		return
	var res: Dictionary = _session.lock_and_resolve()
	if not res["ok"]:
		_log_line("结算失败：%s" % str(res["errors"]))
		return
	_frames = _session.build_replay_frames(res["events"])
	_frame_index = 0
	_phase = "replay"
	_log_line("—— 第 %d 回合结算 ——" % st["round"])
	_refresh_all()

func _on_next() -> void:
	if _phase != "replay":
		return
	if _frame_index >= _frames.size():
		_finish_replay()
		return
	var frame: Dictionary = _frames[_frame_index]
	_frame_index += 1
	var m: Dictionary = _vm.event_text(frame["event"])
	_log_line("[%s] %s" % [m["type"], m["text"]])
	_apply_frame(frame["state"])
	if _frame_index >= _frames.size():
		_finish_replay()
	else:
		_refresh_all()

func _on_play_all() -> void:
	## 自动播放开关：按设置速度逐条播放，可暂停（M2-4）。
	if _phase != "replay":
		return
	_autoplay = not _autoplay
	_auto_timer = 0.0
	_refresh_buttons()

func _process(delta: float) -> void:
	if not _autoplay or _phase != "replay":
		return
	_auto_timer += delta
	var interval: float = SPEED_INTERVAL.get(replay_speed, 0.35)
	while _autoplay and _phase == "replay" and _auto_timer >= interval:
		_auto_timer -= interval
		_on_next()
	if _phase != "replay":
		_autoplay = false

func _apply_frame(state: Dictionary) -> void:
	## 用回放帧刷新显示（帧即真实状态快照，view 不重算）。
	_round_label.text = "第 %d 回合" % state["round"]
	var cards: Dictionary = _vm.build_cards(state, _plan)
	for side: String in ["R", "L"]:
		for c: Dictionary in cards[side]:
			var b: Button = _card_buttons["%s%d" % [side, c["slot"]]]
			var lines: Array = ["[%d] %s · %s" % [c["slot"], c["name"], c["role"]],
				"HP %s  能量 %s" % [c["hp_text"], c["energy_text"]]]
			if c["shield"] > 0:
				lines.append("护盾 %d" % c["shield"])
			if c.get("true_shield", 0) > 0:
				lines.append("真实护盾 %d" % c["true_shield"])
			if c["die"] > 0:
				lines.append("骰%d" % c["die"])
			if not c["alive"]:
				lines.append("— 阵亡 —")
			b.text = "\n".join(lines)
	_refresh_order(state)

func _finish_replay() -> void:
	var st := _session.get_public_state()
	if st["phase"] == "end":
		_phase = "end"
		_show_result(st["winner"])
	else:
		_phase = "prepare"
		_plan = {"actions": {}}
		_selected_slot = 0
		_selected_die = 0
		_undo_stack.clear()
	_refresh_all()

func _show_result(winner: String) -> void:
	var txt := "胜利！" if winner == PLAYER_SIDE else ("失败…" if winner == AI_SIDE else "平局")
	var st := _session.get_public_state()
	var alive := 0
	for u: Dictionary in st["teams"][PLAYER_SIDE]:
		if int(u["hp"]) > 0:
			alive += 1
	var stars: int = SaveService.compute_stars(winner, alive, int(st["round"]), DataRepository.load_table("balance"))
	var lines: Array = [txt, "（%s）" % _session.get_stage_info()["name"]]
	if winner == PLAYER_SIDE:
		best_stars = maxi(best_stars, stars)
		lines.append("本次 %s  最佳 %s" % [_star_text(stars), _star_text(best_stars)])
		if not _result_saved:
			_result_saved = true
			battle_won.emit(_stage_id, stars)
	else:
		lines.append("失败/平局不解锁进度，可重试。")
	_result_label.text = "\n".join(lines)
	_next_stage_btn.visible = winner == PLAYER_SIDE and _next_stage_id() != ""
	_result_panel.visible = true
	_log_line("战斗结束：%s" % txt)

func _star_text(n: int) -> String:
	return "★".repeat(n) + "☆".repeat(3 - n)

func _next_stage_id() -> String:
	for st: Dictionary in DataRepository.load_table("stages")["stages"]:
		var req = st.get("unlockAfter")
		if req != null and String(req) == _stage_id:
			return st["id"]
	return ""

func _on_next_stage() -> void:
	var nid := _next_stage_id()
	if nid != "":
		next_stage_requested.emit(nid)

func _log_line(text: String) -> void:
	_log_text.append_text(text + "\n")
