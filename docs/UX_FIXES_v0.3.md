# 体验修复与战斗反馈打磨 v0.3（M4-2a）

> 日期：2026-12-27；源码基线 `d73229d`（M4-1 r2）+ 本轮工作区改动；线上 <https://achanzi.github.io/dice-battle/>
> 输入：`docs/PLAYTEST_v0.2.md` §6.1 P0/P1 清单、`docs/GDD_v1.0.md`（规则收口）、`docs/WEB_ACCEPTANCE.md`（r2 线上 34/34 基线）。
> 范围铁律：**不新增英雄/关卡/剧情，不改已冻结规则与数值**（`rules_config.json`、`balance.json`、`heroes.json`、`enemies.json`、`stages.json` 本轮零改动，`git diff` 可核）。仅两处经用户明确授权的例外：
> ① AI 权重与释放条件（用户裁定「方案 A 阈值门槛」，授权改 `core/ai/AIController.gd` 的 `_support_gain`）；
> ② `skill_mage` 耗能（用户追加授权 cost 4→3）。
> 数据来源声明：**截至本稿无真人试玩数据**。所有验证均为自动化客观证据（headless 测试、窗口 UI 回归、真实浏览器像素验收、固定种子模拟）；主观体验项一律标「待测」，不以自动化数据冒充主观反馈。

---

## 1. P0/P1 问题逐条处理

### P0-1 回复铁三角导致拖平（PLAYTEST §6.1 P0）

- **现象与复现**：固定种子 20261223，`tests/sim_analysis.gd --n=1000`（r2 基线，`build/sim_analysis_r2.json`）：镜像对局（双方同阵容同 AI）98.4% 打满 30 回合；参谋模式 stage_03 上限触发 70.7%。双守护（磐石壁 300）+ 奶妈（回春术 320）每回合回复量 ≈ 对方输出量，对局磨到回合上限靠存活数判胜。
- **根因**：AI 启发式给回复/护盾的收益是**绝对值量级**（磐石壁 300×M_d 2.0=600），满血/高血量时依然计正分。实测单纯把权重乘小不成立：`shield=0.05` 仍产生约 30 分，足以压过伤害收益（r4 档 n=300 上限反升到 82.3%，`build/sim_ai_r4_quick.json`）。本质是「零收益技能不该释放」缺一个**释放条件**，不是权重大小问题。
- **修复**（经用户裁定方案 A + 授权改 core）：
  - `core/ai/AIController.gd:317/325`：`_support_gain` 新增血量阈值门槛——目标血量比例高于 `heal_hp_threshold`（治疗）/ `shield_hp_threshold`（护盾）时该项收益记 0，AI 改选普攻。阈值走 `data/ai_config.json`（T2 不硬编码），**缺省 1.0 = 不设门槛，行为与旧版完全一致**（向后兼容，`test_support_hp_threshold_gate` 有专项断言）。
  - 做法对齐成熟回合制公开实践（2026-12-27 复核来源）：阴阳师官方维护公告（yys.163.com/gonggao/20181106/23022_783754.html，2018-11-07 正式服：蝴蝶精「祈愿之舞」自动战斗 AI 改为友方生命低于 75% 便治疗，原 50%）；崩坏星穹铁道自动战斗玩家逆向（米游社《自动战斗AI逻辑分析》miyoushe.com/sr/article/39026628：治疗类「存在血量低于 60% 的角色就释放」、三月七护盾「对低于 80% 血量的角色释放，没有就平 A」；fandom Auto-Battle 词条佐证治疗避开高血量单位。玩家目测逆向，非官方口径，如实标注）。
  - 权重定稿 `m4-2a-ai-r5`：`heal_hp_threshold=0.65`、`shield_hp_threshold=0.80`、`heal 1.15→0.2`、`shield 0.55→0.1`、`kill_bonus 220→500`、`kill_target_threat 0.35→1.0`、`energy_spend_penalty 4.0→1.0`、回复单位威胁度上调（守护 0.7→1.2、辅助 1.1→1.5）。
- **阈值选值过程**（用户指示「先跑三档再定」，全部同 n=300 同种子，`--ai-file` 外部表对照，不动工程数据）：

| 档 | heal/shield 阈值 | stage_03 上限 | 镜像上限 | 证据 |
|---|---|---:|---:|---|
| t50 | 0.50 / 0.80 | 80.0% | 69.3% | `build/sim_t50.json` |
| t65 | 0.65 / 0.80 | 79.7% | 71.0% | `build/sim_t65.json` |
| t75 | 0.75 / 0.80 | 80.3% | 71.0% | `build/sim_t75.json` |

  三档（heal 0.8/shield 0.4 权重下）差异很小且上限均 ≈80%，说明**门槛位置不是主旋钮，回复权重才是**。随后固定 0.65/0.80 门槛做权重扫描 wA–wH（`build/sim_w*.json`），最优为 wG（heal 0.2/shield 0.1）：stage_03 胜率 96.7%、上限 61.7%、辅助技能提交 6.14%（全行动口径）、镜像上限 91.7%——在「压低拖平」与「辅助技能不变成死配置」之间取得最优（heal 0.15/shield 0.05 的 wC 上限更低 62.0% 但胜率跌到 80.7%；heal 0.3/shield 0.15 的 wA 上限反弹 90.7%）。0.65/0.80 取「治疗急救线低于护盾预防线」的语义，与星铁逆向结论一致。
- **验证**（定稿后全量 n=1000，`build/sim_analysis_m42a.json` / `sim_m42a_full.log`，`Results: 10 cells ok, 0 bad`，10 格全部 anomalies=0 / illegal=0）：

| 格 | r2 基线（旧 AI） | **m4-2a r5** |
|---|---|---|
| 参谋 stage_03 | 胜 97.4% / 上限 70.7% | **胜 96.5% / 上限 61.9%** |
| 镜像（exhaustive） | 上限 98.4% | **上限 91.1%** |
| 参谋 stage_01/02 | 100%/100%，上限 0.6%/7.4% | 100%/99.5%，上限 0.4%/6.9% |
| 随机合法三关 | 100%/100%/93.8% | 100%/99.8%/92.6%（难度曲线未被破坏） |

- **代价如实登记**：AI 变强是双方的——exhaustive（最优基准）模式下敌方也受益：stage_02 胜率 97.9%→80.3%（上限 8.4%→25.5%）、stage_03 74.8%→61.2%（上限 42.4%→53.8%）。参谋（线上玩家实际用的模式）不受此影响。**镜像上限仍 91.1% 未根治**：根治需动回复量（磐石壁 300/回春术 320），超出本轮授权，继续挂账。
- 主观「拖平感是否缓解」：**待测**（需真人试玩 V2）。

### P1-1 skill_mage 落雷几乎不用（PLAYTEST §6.1 P1）

- **现象与复现**：r2 基线参谋提交率（全行动口径）stage_01 0.03% / stage_02 1.07% / stage_03 1.03%（`build/sim_analysis_r2.json`）。cost 4 需攒 4 回合，期间普攻期望收益更高。
- **根因**：耗能机会成本。只调 AI 权重三版（r1/r2/r3，n=300 同种子）提交率 1.02%→0.86%→0.55% **不升反降**（`build/sim_ai_r*_quick.json`）——权重降低攒能惩罚的同时也降低了回复权重，交互作用下 mage 更没机会。数值问题必须动数值。
- **修复**（经用户追加授权）：`data/skills.json` `skill_mage.energyCost 4→3`，与其余输出技能（贯甲箭/疾锋斩 cost 3）对齐。basePower 2.0、其余技能耗能与回复量零改动。
- **验证**：定稿 n=1000 提交率 stage_01 **0.30%** / stage_02 **1.42%** / stage_03 **1.50%**（三关均高于基线；stage_01 提升 10 倍但绝对值仍低——第 1 关平均 15.8 回合速胜，攒能窗口本来就短，如实记录）。生效率（生效/提交）stage_03 63%。技能说明面板同步显示「消耗 3 能量」（见 §2）。
- 主观「落雷是否值得攒」：**待测**。

### P1-2 胜利瞬间强刷丢进度（PLAYTEST §6.1 P1 / V4）

- **现象与复现**：Godot Web `user://` 经 Emscripten IDBFS 异步落盘（实测窗口 70–1,184ms，WEB_ACCEPTANCE §8.5）。胜利面板出现 ≠ 已落盘；玩家在窗口内强刷（F5）理论上丢本次通关进度。r2 验收脚本靠「刷新前轮询存档」绕开，属掩盖而非修复。
- **根因**：结果面板按钮在 `FS.syncfs` 事务完成前就可点击/可离开，UI 没有任何「保存中」状态。
- **修复**（经用户授权改平台层）：
  - `platform/SaveService.gd:92` `flush_persist(done, timeout_sec=3.0)`：落盘确认原语。非 Web/未注入钩子同帧完成（桌面 FileAccess 同步写无窗口）；重入合并（pending 期间重复 flush 挂同一次确认）；SceneTreeTimer 超时兜底（钩子失效不永久卡死）；`_finish_persist` 保证回调恰一次。
  - `view/GameRoot.gd:28` `_web_persist_hook`：Web 上驱动 `Module.FS.syncfs(false, cb)`，IndexedDB 写事务完成才回调（JavaScriptBridge create_callback 持引用防 GC）。
  - `view/BattleView.gd:930` `_show_result`：胜利时三个结果按钮先禁用并显示「正在保存进度…」，发 `persist_requested` 信号 → GameRoot 写档 + flush → 确认后 `enable_result_actions()`（`BattleView.gd:965`）。失败/平局无落盘直接可操作。独立运行（无 GameRoot）信号无连接则立即启用，不卡死。
- **验证**：
  - 单元：`tests/test_save_service.gd:186` `test_flush_persist_hook_and_timeout`（默认钩子同帧完成 / 延迟钩子 pending→恰一次回调 / 永不回调超时兜底 / 重入合并），脚本 **41 passed, 0 failed, exit=0**。
  - 真实浏览器：验收脚本新增「胜利面板出现后**立即**强刷」检查——不等待、不轮询，面板出现即 `page.reload()`。本地 run 10 **PASS**（`reload=4014ms before=true after=true`，瞬刷后第 2 关仍解锁）；线上复测见 §7。
- 主观「保存提示是否可感知」：**待测**。

---

## 2. 战斗可读性（任务书交付 2）

原则：**全部数据取自 core 事件或 service 只读接口，UI 零重复计算公式**。新增 5 个 ViewModel 映射（`view/BattleViewModel.gd`），每个都有专项测试（§5）。

| 项 | 实现 | 数据来源 |
|---|---|---|
| 行动顺序条 | `order_bar`（L194）：12 步固定序列，当前行动者「▶当前」、下一名「→下一」、阵亡「（阵亡）」文字标记 + 颜色双通道；准备阶段下一名=首位存活 | `get_action_order()` + 公开快照 hp |
| 结算明细 | `action_detail`（L160）：每条 ACTION 下追加 `↳ 点数×2.0 | 克制×1.5 | 暴击! | 防御减伤25% | 护盾吸收N | 最终伤害N | HP a→b` | 直取事件字段 `point_multiplier/counter_multiplier/crit/defense_reduction/absorbed/absorbed_true/damage/hp_before/hp_after`，测试用真实事件流交叉验证「映射值==事件值」 |
| 技能说明面板 | `skill_panel`（L224）：名称/普攻或技能/消耗 N 能量/效果类型/目标范围（敌方单体/友方单体）/持续回合/点数规则（大于×2.0 小于×0.5 同点无效）/不可用原因 | `get_skill_info()` 只读接口；倍率文案读 `rules_config.json` 冻结值，不写死 |
| 回合结束摘要 | `round_summary`（L243）：`◆ 第 N 回合摘要：我方伤害/击杀/减员/能量±X；敌方…` | 从本回合事件流累计；实际扣血=伤害−双盾吸收（与 sim_analysis 同口径）；能量净变化直取 ENERGY 事件 `amount`，测试交叉验证 |
| 锁定确认文案 | `lock_confirm_text`（L283）：行动数 + 不可撤销提示 | plan.actions.size() |

选中态与不可用原因（`view/BattleView.gd`）：

- 骰子：选中 `[N]`、已用 `N✓`（`_refresh_dice` L474），不只靠颜色/禁用态。
- 英雄卡片：选中「◆ 选中」、被集火「◀ 被集火 ×N」、目标「◎ 目标」、阵亡「— 阵亡 —」+ 卡片禁用。
- 技能按钮：选中「普攻 ✓/技能 ✓」，能量不足显示「技能（能量不足）」+ tooltip 原因（service 给的 reason）。
- 锁定不可用时：按钮 tooltip + 底部提示行「待完善：<首条错误原因>」（`_hint_text` L575）。
- 血条：每张卡片底部 ProgressBar（`_build_cards` L378），锚点贴底横贯卡宽；HP 数字仍在文字行，血条是冗余通道不是唯一通道。

## 3. 操作反馈（任务书交付 3）

- **锁定前确认**：点「锁定回合」先弹全屏遮罩确认层（`_on_lock` L713）——「确认锁定本回合？6 名英雄将按方案行动，锁定后不可撤销。」+「确认锁定/再改改」两按钮。取消保留方案回到准备阶段；确认才提交结算（`_on_confirm_lock` L726）。遮罩 `MOUSE_FILTER_STOP` 铺满全屏，确认期间背景按钮物理点不到（不只靠 disabled）；同时 `_refresh_buttons`（L550）把撤销/清空/参谋/锁定/返回全部禁用。确认框用不透明深色底 + 亮边框（`_opaque_panel_style` L369，默认主题 Panel 半透明会让文字压在战场卡片上，实测截图发现后修复）。
- **结算播放期间防重复操作**：编辑类按钮 prep=false 全禁用；「下一步」在自动播放中禁用（L564）；「自动播放/暂停播放」是开关，文案随状态切换；返回按钮播放中禁用。
- **颜色不作唯一提示**：上述所有状态（当前/下一/阵亡/选中/目标/已用/不可用/暴击/闪避/同点）都有文字或符号标记；CLASH/MISS/CRIT 日志文案含「同点/未命中/暴击」（`test_event_status_markers` 断言）。

## 4. 非阻塞 Tween 反馈（任务书交付 4）

全部 `create_tween()` 非阻塞，不打断操作流（`view/BattleView.gd`）：

| 反馈 | 实现 | 参数 |
|---|---|---|
| 血量条变化 | `_set_hp_bar`（L821）：回放帧应用时血条 0.25s QUAD/EASE_OUT 过渡；重入先 kill 旧 Tween；准备阶段直接赋值不动画 | 12 条独立 Tween，`_restart` 全部清理 |
| 伤害数字/提示飘字 | `_event_fx`（L837）+ `_float_text`（L876）：ACTION「-N」（暴击追加「暴击!」）、CLASH「同点无效」、MISS「闪避」、HEAL「+N」、SHIELD「盾+N」、KILL「击杀!」；全部取自事件字段 | 0.7s 上浮 34px + 淡出，深色描边保证压字可读，完毕 queue_free |
| 骰子落位 | `_dice_pop`（L899）：分配骰子后卡片 1.06→1.0 缩放回弹 | 0.18s BACK/EASE_OUT，用 offset_transform 不与容器布局打架 |

飘字层 `MOUSE_FILTER_IGNORE` 不拦鼠标。主观「反馈是否舒服/过量」：**待测**。

## 5. 测试（任务书交付 5）

新增/扩展（全部先红后绿或随实现同交）：

| 脚本 | 新增内容 | 结果 |
|---|---|---|
| `tests/test_view_model.gd` | 7 个新用例：`action_detail_from_core_fields`（含真实事件流交叉验证）、`action_detail_shield_and_zero`、`order_bar_states`（当前/下一/阵亡跳过/末步无下一）、`skill_panel_text`（消耗/范围/倍率规则/不可用原因）、`round_summary`（与逐事件累计交叉验证）、`lock_confirm_text`、`event_status_markers` | **698 passed, 0 failed** |
| `tests/test_ai_legal.gd` | `test_support_hp_threshold_gate`（L268）：满血收益 0 / 半血放行 / 0.7 血量治疗拦护盾放 / **缺省阈值向后兼容** / 门槛开启后 30 回合整局仍合法 | **5730 passed, 0 failed** |
| `tests/test_save_service.gd` | `test_flush_persist_hook_and_timeout`（L186）：四场景（同帧/异步/超时/重入） | **41 passed, 0 failed** |
| `tests/test_ui_layout.gd` | 可读性断言：控件在屏内≠可读——顺序条标签实际宽高（曾压成 1px 竖排单字）、血条贴卡片底边横贯卡宽（曾居中切断文字）、确认层全屏遮罩/两按钮并排/不透明底 | **123 passed, 0 failed** |
| `tests/ui_autoplay.gd`（窗口） | 确认层弹出/取消保留方案/确认才结算/编辑禁用；日志含结算明细与回合摘要；fast 档帧守卫 | **23 passed, 0 failed, exit=0** |
| `tests/ui_progress_play.gd`（窗口） | 流程适配确认层 | **28 passed, 0 failed, exit=0**（先 `--reset` 清档） |
| `tests/ui_restart_check.gd`（窗口） | 既有回归 | **0 failed, exit=0** |
| `tests/sim_analysis.gd` | 诊断工具扩展 `--cells=`/`--ai-file=`（同 n 对照实验不动工程数据） | 10 cells ok |

全量门禁（导出前，13 脚本）：**13/13 exit=0，6,944 项断言通过，0 失败**（`build/export_m42a_r5.log`；r2 基线 6,152 → +792）。

窗口模式实际命令（`tests/ui_*.gd` 依赖真实渲染，不加 `--headless`）：

```bash
D:/Godot/Godot_v4.7.2-stable_win64.exe --path . --script res://tests/ui_autoplay.gd        # 23/0 exit=0
D:/Godot/Godot_v4.7.2-stable_win64.exe --path . --script res://tests/ui_restart_check.gd   # 0 failed exit=0
D:/Godot/Godot_v4.7.2-stable_win64.exe --path . --script res://tests/test_ui_layout.gd     # 123/0 exit=0
D:/Godot/Godot_v4.7.2-stable_win64.exe --headless --path . --script res://tests/ui_progress_play.gd -- --reset
D:/Godot/Godot_v4.7.2-stable_win64.exe --path . --script res://tests/ui_progress_play.gd   # 28/0 exit=0
```

注：`ui_progress_play` 首跑 26/2，FAIL 项为「初始第2/3关锁定」——根因是前序会话遗留的已通关存档，非代码 Bug；`--reset` 清档后全绿。如实记录。

## 6. 验收脚本判据修复（`scripts/web_acceptance.mjs`，游戏源码零关联）

M4-2a 改了 UI（确认层/血条/顺序条/不透明面板），旧像素判据四处失效，逐一用「暴露中间量 + 逐行灰度 dump」定位根因后修复（诊断脚本与日志在 `build/probe_*`，gitignore 内）：

| # | 症状 | 根因（实测证据） | 修复 |
|---|---|---|---|
| 1 | 掉血/阵亡后 `grid=0` | 卡片行间隙主体灰度 77，但阵亡卡片顶部抗锯齿杂色（41/53/63）经 3×3 闭运算膨胀桥接 6px 间隙，右列两卡粘成 h=206 一块（probe_grid13/14） | `detectGrid`（L230）改行/列投影切带，零星杂色远低于阈值天然免疫；血条填充 126 计入卡片内部 |
| 2 | 第 13 回合起 `ops=5` → 推进死循环 | 详情面板 fit_content 随文字行数变高把操作列下推，第 6 按钮落到 y645–675，被搜索下界 0.92×720=662 截成 18px 丢弃（probe_ops17 + 离线重放 bands 逻辑确证） | 下界 0.92→0.98（L156）；另加 ≤3px 碎片合并兜底（真实按钮间隙 4px 不会误粘）。视图侧同步把详情面板改固定高度+内置滚动（`BattleView.gd:238`），消除位移本身 |
| 3 | 回放永不推进 `result=timeout` | `_on_play_all` 是开关，旧 advanceReplay 把播放中的「暂停播放」当「自动播放」反复点 → 开→关→开→关 | `advanceReplay`（L493）重写：手动单步为主，nextOn 才点下一步；仅「自动播放未开且下一步不可用」才补点一次 ops[5] |
| 4 | 结果面板 `panel` 永远 null | `comps()` 第 9 参 tol 是「以 lo 为中心的容差」不是区间：`comps(...,22,30,...,tol=2)` 实际只匹配 20–24，而新不透明面板按钮灰度 27、底 31 全落空（probe_panel19 输出 `pb=[]`） | 改区间模式 `comps(...,24,29,...,false,0)`（L347），宽度上限放到 0.22W 覆盖失败面板 216px 按钮 |

新增 5 项检查（34→39）：确认层弹出（不直接结算）、遮罩拦鼠标（确认层激活时背景 ops 判空）、「再改改」取消回准备、**V4 瞬刷不丢进度**（不轮询直接 reload）、瞬刷后第 2 关仍解锁。

本地全量验收（r5 导出物，`python -m http.server 8092 --directory build/web`）：

```bash
WB_ACC_NO_PROXY=1 node scripts/web_acceptance.mjs http://127.0.0.1:8092/ --out screenshots/web_local_m42a
# checks: 39/39 passed, exit=0（14:42:33→14:56:12 UTC，13m39s；build/acc_local_m42a10.log）
```

关键结果：必败局 30 回合判负（失败面板真实识别）；参谋三关 9/20/26 回合全胜；V4 瞬刷 PASS；5 档分辨率（1920×1080/1366×768/1280×720/1024×600/960×540）全部 cards=3 dice=6 grid=12 ops=6；console error 0 / 未捕获异常 0 / 失败请求 0。本地首帧 5,436ms（r2 本地基线 ≈5.4s，无回归）。

## 7. 重导出、重部署与线上复测（任务书交付 6）

完整链路：**重跑门禁 → 重导出 → 重部署 → 线上复验**，未只改线上产物。

实际命令与结果：

```bash
python scripts/export_web.py
# exit=0；门禁 13/13 脚本、6,944 断言；12 文件 52,211,325 B (49.79 MB)，zip 22,029,109 B (21.01 MB)
# 完整日志 build/export_m42a_r5.log

# 部署：git push 通道被本机代理 504 拦截（CONNECT tunnel failed，实测多次），
# 改用 GitHub Git Data API（blobs → trees → commits → refs PATCH，与 M3 首次部署同通道）：
#   仅 index.html / index.pck 两个 blob 变化（其余 10 文件 SHA 与线上逐一相同，含 wasm）
#   tree 499a454 → commit b96904845a4820cda52ef9883c94603ed33ff24d（父 44862c3，快进，force=false）
#   refs/heads/gh-pages PATCH → 200；main 分支与 v0.2-mvp 标签未动

node scripts/web_acceptance.mjs https://achanzi.github.io/dice-battle/ --out screenshots/web_online_m42a
# checks: 39/39 passed, exit=0（15:57:38→16:13:08 UTC，15m30s；build/acc_online_m42a2.log）
```

线上产物核验：`index.html` 5,454 B（blob `507f799` 与新导出一致）、`index.pck` **12,367,356 B**（application/octet-stream）、`index.wasm` 39,514,754 B（application/wasm，与 r2 逐字节相同）。

线上复验关键结果（与 r2 §5.3 对照）：

| 项 | r2（2026-12-26） | **m4-2a（本次）** |
|---|---|---|
| 检查项 | 34/34 exit=0 | **39/39 exit=0**（+5：确认层弹出/遮罩拦鼠标/取消回准备/V4 瞬刷/瞬刷后解锁） |
| 必败局 | 30 回合判负、不解锁、可重试 | 同（30 回合，行为不变） |
| 参谋通关回合 | 15 / 15 / 18 | **9 / 20 / 26**（AI r5 集火强化：第 1 关速胜；第 3 关回复门槛使对局更长但不再拖满——26<30） |
| 星级（存档） | ★2/★2/★1（5/9） | **★2/★1/★1（4/9）**（`{"stage_01":2,"stage_02":1,"stage_03":1}`；第 2 关 20 回合>15 失快速星。星级下降是 AI 双方共用强化的副作用，登记于 §8） |
| **V4 瞬刷** | 未测（脚本靠轮询绕开） | **PASS**：胜利面板出现即 reload（不等待不轮询），进度保留、第 2 关仍解锁（reload 全程 9,248ms，含线上 wasm 重载） |
| 确认层 | 无此功能 | 弹出确认（两按钮 [571,373]–[707,403]）、遮罩拦鼠标（背景 ops=0）、「再改改」取消回准备，全 PASS |
| 刷新进度保留 / IndexedDB | 通过 | 通过（stage_01 落盘 410ms、stage_03 落盘见 report；`/userfs` v21 直读三关记录） |
| console error / 404 / 未捕获异常 | 0 | **0 / 0 / 0** |
| 首帧 | 14,300ms（网络波动） | **10,729ms**（nav→首帧 13,024ms；pck +2.34MB 下无加载回归，波动范围内） |
| 5 档分辨率矩阵 | 全通过 | 全通过（1920×1080/1366×768/1280×720/1024×600/960×540，cards=3 dice=6 grid=12 ops=6） |

包体变化：总 47.56→**49.79 MB**（+2.23MB），全部来自 pck（10,028,160→12,367,356 B，新增测试/验收截图被 `all_resources` 打包，见 §8.3）；wasm 零变化。zip 19.11→**21.01 MB**。

过程如实记录：第一次线上复测（`build/acc_online_m42a.log`）在必败局第 16 回合时会话中断、后台任务丢失，该次作废；本节数据全部来自重跑的完整一轮（39/39，报告 `screenshots/web_online_m42a/report.json`）。

## 8. 已知代价与未解项（如实登记）

1. **exhaustive 模式敌方同步变强**：stage_02 胜率 97.9%→80.3%、stage_03 74.8%→61.2%，上限率上升（§1 P0-1 表）。这是「AI 权重双方共用」的固有代价；线上玩家用的 coordinate 模式胜率基本持平（96.5% vs 97.4%）。若未来要求 exhaustive 基准不变难，需引入敌我差异化权重（超本轮授权）。
2. **镜像上限仍 91.1%**：回复量（磐石壁 300/回春术 320）未动（超授权），拖平只能缓解不能根治。挂账至数值授权。
3. **包体上涨**：pck 10,028,160→12,367,356 B（+2.34MB）。原因是新增验收/测试截图被 `all_resources` 过滤器打包（WEB_ACCEPTANCE 已知限制③），非游戏资源增长；wasm 39,514,754 B 逐字节不变。导出排除截图目录需总导演确认后另行任务。
4. **线上星级下降**：参谋三关回合 15/15/18→9/20/26，星级 5/9→4/9（第 2 关 20 回合失快速星）。第 1 关速胜是击杀线强化的正向效果；第 2/3 关变长是回复门槛让敌方奶妈不再空转、对局更实的副作用。`fast_clear_round=15` 一刀切阈值问题（PLAYTEST T2/P2）因此更突出，分档建议继续挂账。
5. **星级阈值分档（P2）、真人试玩（P2）、浏览器覆盖/竖屏（P3）**：本轮范围外，未做。
6. **待测清单（无真人数据，不编造）**：拖平主观缓解感（V2）、落雷攒能价值感、保存提示可感知度、Tween 反馈舒适度、确认层是否打断节奏、顺序条/明细日志实际阅读体验、非 Chromium 浏览器（V5）、0 伤害挫败感（V6）。

## 9. 交付自检

- 事实核对：本文全部数字取自 `build/export_m42a_r5.log`、`build/sim_analysis_m42a.json`、`build/sim_analysis_r2.json`、`build/sim_t50/t65/t75.json`、`build/sim_wG.json`、`build/acc_local_m42a10.log`、`screenshots/web_local_m42a/report.json` 与各测试日志原文；技能提交率统一用 PLAYTEST §4.3 口径（占全部行动比）。
- 范围核对：`git status` 改动仅 `core/ai/AIController.gd`（授权）、`data/ai_config.json`、`data/skills.json`（授权 1 项）、`platform/SaveService.gd`、`view/BattleView.gd`、`view/BattleViewModel.gd`、`view/GameRoot.gd`、`scripts/web_acceptance.mjs`、7 个测试脚本与截图；`rules_config/balance/heroes/enemies/stages` 零改动。
- 发现并修正：验收脚本 4 处判据 Bug（§6，含一处 comps tol 语义误用）；ui_progress 首跑 FAIL 为遗留存档非代码 Bug（§5）；r4「只调权重」路线实测不成立后改走授权的阈值门槛路线（§1）。
- 检索说明：本轮为本地工程实施与验证，事实依据以项目内权威文档（GDD.mdc 全文、GDD_v1.0、MVP_RULES、PLAYTEST、WEB_ACCEPTANCE）与实测日志为准；AI 释放条件设计参照的阴阳师/星铁公开做法已在 `data/ai_config.json` note 中记录出处（前序会话经联网检索核实）。
- 未核实项：§8 待测清单全部标注。线上复测已完成（§7，39/39 exit=0），无遗留未核实项。
- 交付时线上状态：gh-pages `b969048`（M4-2a 构建），<https://achanzi.github.io/dice-battle/> 可直接游玩。
