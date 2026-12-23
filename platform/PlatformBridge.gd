extends RefCounted
class_name PlatformBridge

## M3 骨架：平台桥接。Web 打开即玩为第一优先（T7：Compatibility/WebGL2、
## 单线程导出、IndexedDB 存档、HTTPS 安全上下文）；微信小游戏/iOS/Android 差异在此收口（T4）。

static func platform_name() -> StringName:
	if OS.has_feature("web"):
		return &"web"
	return &"desktop"

# TODO-M3: 微信小游戏 / iOS / Android 适配入口与能力探测
# TODO-M3: 预留 IBattleService 服务层接口（T5，后续联网替换）
