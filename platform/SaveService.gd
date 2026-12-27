extends RefCounted
class_name SaveService

## M2-4：存档服务（关卡进度、最佳星级、设置）。
## 版本化 JSON + 原子写（tmp→bak→rename）+ 损坏/版本回退。
## Web 端 Godot user:// 由引擎映射到 IndexedDB，无需平台 SDK（T7/A16）。
## 进度/星级为纯静态逻辑，可 headless 单测；不触碰 core 战斗规则。

const SAVE_VERSION := 1
const DEFAULT_PATH := "user://save.json"
const SPEEDS := ["slow", "normal", "fast"]

var _path: String

## M4-2a P1（V4 瞬刷丢进度）：Web IDBFS 异步落盘确认。
## persist_hook 由持有方（GameRoot）注入：Web 上驱动 JS 侧 FS.syncfs(false, cb)，
## 落盘事务完成才调 cb；默认钩子（非 Web/未注入）同帧完成。
## flush_persist 带超时兜底：钩子失效也不会永久卡住结果面板。
var persist_hook: Callable = Callable()
var persist_pending: bool = false
var _persist_done_cb: Callable = Callable()
var _persist_watch: SceneTreeTimer = null

func _init(path: String = DEFAULT_PATH) -> void:
	_path = path

# --- 纯逻辑：进度与星级 ----------------------------------------------------

static func default_progress() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"unlockedStage": "stage_01",
		"clearedStages": {},
		"settings": {"replaySpeed": "normal"},
	}

## 关卡状态：locked / available / cleared（已通关仍可重打）。
static func stage_status(data: Dictionary, stage_id: String, stages: Array) -> String:
	if (data["clearedStages"] as Dictionary).has(stage_id):
		return "cleared"
	for st: Dictionary in stages:
		if st["id"] != stage_id:
			continue
		var req = st.get("unlockAfter")
		if req == null or (data["clearedStages"] as Dictionary).has(String(req)):
			return "available"
		return "locked"
	return "locked"

## 胜利：记录最佳星级（只升不降）并按 unlockAfter 链解锁下一关。
static func apply_win(data: Dictionary, stage_id: String, stars: int, stages: Array) -> void:
	var cleared: Dictionary = data["clearedStages"]
	cleared[stage_id] = maxi(int(cleared.get(stage_id, 0)), stars)
	for st: Dictionary in stages:
		var req = st.get("unlockAfter")
		if req != null and String(req) == stage_id:
			data["unlockedStage"] = st["id"]

## 结算入口：只有明确胜利才改进度；失败/平局不动（M2-4 裁定）。
static func apply_result(data: Dictionary, stage_id: String, winner: String, stars: int, stages: Array) -> void:
	if winner == "R":
		apply_win(data, stage_id, stars, stages)

## 通关星级：胜利1★ + 全员存活1★ + 快速通关1★（阈值走 balance.json）。
static func compute_stars(winner: String, alive_count: int, end_round: int, balance: Dictionary) -> int:
	if winner != "R":
		return 0
	var cfg: Dictionary = balance.get("stage_stars", {})
	var fast_round: int = int(cfg.get("fast_clear_round", 15))
	var stars := 1
	if alive_count >= 6:
		stars += 1
	if end_round <= fast_round:
		stars += 1
	return stars

static func all_cleared(data: Dictionary, stages: Array) -> bool:
	for st: Dictionary in stages:
		if not (data["clearedStages"] as Dictionary).has(st["id"]):
			return false
	return true

static func total_stars(data: Dictionary) -> int:
	var total := 0
	for id: String in data["clearedStages"]:
		total += int(data["clearedStages"][id])
	return total

## 请求落盘确认：done 在「IndexedDB 事务完成」或「超时兜底」后恰调用一次。
## 非 Web / 未注入钩子：立即完成（桌面 FileAccess 同步写，无异步窗口）。
## 重入：pending 期间的重复 flush 挂到同一次确认，不叠加回调。
func flush_persist(done: Callable, timeout_sec: float = 3.0) -> void:
	if persist_pending:
		var prev := _persist_done_cb
		_persist_done_cb = func() -> void:
			if prev.is_valid():
				prev.call()
			if done.is_valid():
				done.call()
		return
	if not persist_hook.is_valid():
		if done.is_valid():
			done.call()
		return
	persist_pending = true
	_persist_done_cb = done
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		_finish_persist()  # 无场景树（纯 headless 工具）无法定时，直接完成
		return
	_persist_watch = tree.create_timer(timeout_sec)
	_persist_watch.timeout.connect(_finish_persist, CONNECT_ONE_SHOT)
	persist_hook.call(_finish_persist)

func _finish_persist() -> void:
	if not persist_pending:
		return  # 钩子与超时只生效一次
	persist_pending = false
	var cb := _persist_done_cb
	_persist_done_cb = Callable()
	_persist_watch = null
	if cb.is_valid():
		cb.call()

# --- 原子写与防御式加载 ----------------------------------------------------

## tmp 写入 → 旧档转 .bak → rename 就位；任一步失败返回 Error，旧档不毁。
func save(data: Dictionary) -> Error:
	var tmp := _path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	if not f.store_string(JSON.stringify(data)):
		return ERR_FILE_CANT_WRITE
	f.close()
	if FileAccess.file_exists(_path):
		var bak_err := DirAccess.rename_absolute(
			ProjectSettings.globalize_path(_path), ProjectSettings.globalize_path(_path + ".bak"))
		if bak_err != OK:
			return bak_err
	return DirAccess.rename_absolute(
		ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(_path))

## 依次尝试主档/.bak：解析→版本检查→结构校验→int 归一化；全失败回退初始进度。
func load_or_default() -> Dictionary:
	for p: String in [_path, _path + ".bak"]:
		if not FileAccess.file_exists(p):
			continue
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(p))
		if not (parsed is Dictionary):
			continue
		var d: Dictionary = parsed
		if int(d.get("version", 0)) != SAVE_VERSION:
			continue  # 版本不兼容（含过新）：拒绝，尝试下一候选
		var normalized := _normalize(d)
		if not normalized.is_empty():
			return normalized
	return default_progress()

## 结构校验 + JSON float→int 归一化；非法返回 {}。
static func _normalize(d: Dictionary) -> Dictionary:
	if not (d.get("clearedStages") is Dictionary) or not (d.get("settings") is Dictionary):
		return {}
	if not (d.get("unlockedStage") is String):
		return {}
	var cleared := {}
	for id: String in d["clearedStages"]:
		var stars := int(d["clearedStages"][id])
		if stars < 1 or stars > 3:
			return {}
		cleared[id] = stars
	var speed: String = d["settings"].get("replaySpeed", "normal")
	if not SPEEDS.has(speed):
		speed = "normal"
	return {
		"version": SAVE_VERSION,
		"unlockedStage": d["unlockedStage"],
		"clearedStages": cleared,
		"settings": {"replaySpeed": speed},
	}
