extends Control

## M2-4：界面流转调度（选关 ↔ 战斗）。
## 持有唯一 SaveService 与进度数据；每次开战由 BattleView 经 BattleService.start_stage
## 新建全新 BattleState（不继承 HP/能量/骰子）。只有胜利才落盘（BattleView 回调）。

signal battle_finished(stage_id: String, winner: String, stars: int)

var _save: SaveService
var _data: Dictionary
var _stages: Array
var _select_view: Control
var _battle_view: Control

var _persist_cb: JavaScriptObject = null  # Web 落盘确认回调（保持引用防 GC）

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_save = SaveService.new()
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		_save.persist_hook = _web_persist_hook
	_data = _save.load_or_default()
	_stages = DataRepository.load_table("stages")["stages"]
	_show_select()

## M4-2a P1（V4）：Web 上把落盘确认交给 Emscripten FS.syncfs(false, cb)——
## IndexedDB 写事务完成才回调，胜利面板按钮在确认后才启用，消除瞬刷丢进度窗口。
func _web_persist_hook(done: Callable) -> void:
	var jb := Engine.get_singleton("JavaScriptBridge")
	_persist_cb = jb.create_callback(func(_args: Array) -> void: done.call())
	var win: JavaScriptObject = jb.get_interface("window")
	win.set("__wbPersistDone", _persist_cb)
	jb.eval("""
(function(){
	var notify = function(){ if (window.__wbPersistDone) { window.__wbPersistDone(); } };
	try {
		var m = (typeof Module !== 'undefined') ? Module : window.Module;
		if (m && m.FS && m.FS.syncfs) {
			m.FS.syncfs(false, function(err){
				if (err) { console.error('save syncfs failed: ' + err); }
				notify();
			});
			return;
		}
	} catch (e) { console.error('save syncfs error: ' + e); }
	notify();
})();
""", true)

func _show_select() -> void:
	_clear_children()
	_select_view = preload("res://view/StageSelectView.gd").new()
	add_child(_select_view)
	_select_view.setup(_data, _stages)
	_select_view.stage_chosen.connect(_start_battle)
	_select_view.speed_changed.connect(_on_speed_changed)

func _start_battle(stage_id: String) -> void:
	if SaveService.stage_status(_data, stage_id, _stages) == "locked":
		return
	_clear_children()
	_battle_view = preload("res://view/BattleView.gd").new()
	_battle_view.stage_id = stage_id
	_battle_view.replay_speed = _data["settings"]["replaySpeed"]
	_battle_view.best_stars = int(_data["clearedStages"].get(stage_id, 0))
	add_child(_battle_view)
	_battle_view.back_to_select.connect(_on_back_to_select)
	_battle_view.next_stage_requested.connect(_start_battle)
	_battle_view.battle_won.connect(_on_battle_won)
	_battle_view.persist_requested.connect(_on_persist_requested)

func _on_battle_won(stage_id: String, stars: int) -> void:
	SaveService.apply_win(_data, stage_id, stars, _stages)
	var err := _save.save(_data)
	if err != OK:
		push_error("GameRoot: 存档写入失败 %d" % err)
	battle_finished.emit(stage_id, "R", stars)

## M4-2a P1（V4）：BattleView 请求落盘确认 → flush 后解锁结果面板按钮。
func _on_persist_requested() -> void:
	var view := _battle_view
	_save.flush_persist(func() -> void:
		if is_instance_valid(view):
			view.enable_result_actions()
	)

func _on_back_to_select() -> void:
	_show_select()

func _on_speed_changed(speed: String) -> void:
	_data["settings"]["replaySpeed"] = speed
	var err := _save.save(_data)
	if err != OK:
		push_error("GameRoot: 设置保存失败 %d" % err)

func _clear_children() -> void:
	for c in get_children():
		c.queue_free()
		remove_child(c)
	_select_view = null
	_battle_view = null
