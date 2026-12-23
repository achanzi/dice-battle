extends Control

## M2-4：选关界面。3 关状态卡（未解锁/可挑战/已通关★）+ 全部通关横幅 + 回放速度设置。
## 只做展示与信号转发；进度判定全部走 SaveService 静态纯逻辑。

signal stage_chosen(stage_id: String)
signal speed_changed(speed: String)

const STATUS_TEXT := {"locked": "未解锁", "available": "可挑战", "cleared": "已通关"}
const SPEED_TEXT := {"slow": "慢速", "normal": "正常", "fast": "快速"}

var _data: Dictionary
var _stages: Array
var _cards := {}          # stage_id -> Button
var _banner: Label
var _speed_option: OptionButton

func setup(data: Dictionary, stages: Array) -> void:
	_data = data
	_stages = stages
	_build_ui()
	refresh()

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 24)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 16)
	margin.add_child(root)

	var title := Label.new()
	title.text = "《暂定名》主线关卡"
	title.add_theme_font_size_override("font_size", 28)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(title)

	_banner = Label.new()
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 20)
	_banner.modulate = Color(1.0, 0.9, 0.4)
	root.add_child(_banner)

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 20)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(row)
	for st: Dictionary in _stages:
		var wrap := CenterContainer.new()
		wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(wrap)
		var b := Button.new()
		b.custom_minimum_size = Vector2(300, 220)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.pressed.connect(_on_stage_pressed.bind(st["id"]))
		wrap.add_child(b)
		_cards[st["id"]] = b

	var settings_row := HBoxContainer.new()
	settings_row.add_theme_constant_override("separation", 12)
	settings_row.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(settings_row)
	var speed_label := Label.new()
	speed_label.text = "战斗回放速度："
	settings_row.add_child(speed_label)
	_speed_option = OptionButton.new()
	for key: String in SaveService.SPEEDS:
		_speed_option.add_item(SPEED_TEXT[key])
	_speed_option.item_selected.connect(_on_speed_selected)
	settings_row.add_child(_speed_option)
	var hint := Label.new()
	hint.text = "（控制结算自动播放的逐条间隔；胜利后自动保存进度）"
	hint.modulate = Color(0.7, 0.7, 0.7)
	settings_row.add_child(hint)

func refresh() -> void:
	for st: Dictionary in _stages:
		var id: String = st["id"]
		var status: String = SaveService.stage_status(_data, id, _stages)
		var b: Button = _cards[id]
		var lines: Array = ["第 %d 章" % int(st["chapter"]), st["name"], "", STATUS_TEXT[status]]
		if status == "cleared":
			var stars: int = int(_data["clearedStages"][id])
			lines.append("最佳 %s（可重打刷新）" % _star_text(stars))
		elif status == "locked":
			lines.append("通关前一章后解锁")
		b.text = "\n".join(lines)
		b.disabled = status == "locked"
		b.modulate = Color(0.55, 0.55, 0.55) if status == "locked" else Color.WHITE
	if SaveService.all_cleared(_data, _stages):
		_banner.text = "🎉 全部通关！总星级 %s %d/%d" % [_star_text(1), SaveService.total_stars(_data), _stages.size() * 3]
	else:
		_banner.text = "通关进度：%d/%d" % [(_data["clearedStages"] as Dictionary).size(), _stages.size()]
	_speed_option.select(SaveService.SPEEDS.find(_data["settings"]["replaySpeed"]))
	for st: Dictionary in _stages:
		var b: Button = _cards[st["id"]]
		if not b.disabled:
			b.grab_focus()
			break

func _star_text(n: int) -> String:
	return "★".repeat(n) + "☆".repeat(3 - n)

func _on_stage_pressed(stage_id: String) -> void:
	stage_chosen.emit(stage_id)

func _on_speed_selected(index: int) -> void:
	speed_changed.emit(SaveService.SPEEDS[index])
