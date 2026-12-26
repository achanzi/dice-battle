# GDD v1.0 收口稿（M4-1，MVP 复盘版）

> 整理日期：2026-12-26
> 定位：在 GDD v0.2（`.codebuddy/rules/GDD.mdc`，权威原文）与 `docs/MVP_RULES.md`（v0.1 冻结条款）之上，**按已上线实现（`v0.2-mvp`，commit `79bcd60`）如实收口**的规则汇总稿。
> 铁律：**本稿不改变任何已上线行为**。所有「当前值」均逐条对照代码与 `data/rules_config.json` 核实；凡 GDD 标注「待确认/暂定」的项，一律保留原默认并单列 §5 待策划确认表，确认前不得改配置收敛。
> 阅读顺序：GDD v0.2 原文 → MVP_RULES 冻结条款 → 本稿（实现口径汇总）→ `docs/属性设定.md`（伤害/护盾裁定细则，原 `docs/数值.md`）。

---

## 0. 文档状态

| 项目 | 内容 |
|---|---|
| 版本 | v1.0 收口稿（非上市定稿；§5 待确认项收敛后方可称上市级） |
| 基线 | 标签 `v0.2-mvp`；线上 <https://achanzi.github.io/dice-battle/> |
| 已通过验收 | A1–A15（13 个 headless 脚本，4,999 断言）；A16 线上 34/34（`docs/WEB_ACCEPTANCE.md` §5.2） |
| 本次复盘产物 | 本稿、`docs/PLAYTEST_v0.2.md`、`tests/sim_analysis.gd` 诊断、`data/balance.json` 首轮平衡调整 |
| 范围约束 | 不做美术/剧情/新英雄/新系统；不改已通过的规则内核（`core/` 零改动） |

## 1. Q1–Q10 收口总表

「状态」列：**已确认** = GDD 原文用户明确回答；**默认（待确认）** = GDD 标注待确认，按默认实现并留开关；**暂定（开关）** = GDD 明示暂定。

| # | 问题 | 当前实现（与代码一致） | 配置开关（`data/rules_config.json`） | 状态 |
|---|---|---|---|---|
| Q1 | 6 枚骰子是否必须全部用完 | 全员存活时 `{1..6}` 各用一次、每英雄恰好 1 枚、无重复无闲置；有英雄死亡时，存活英雄各分 1 枚互不重复，剩余骰子闲置（死亡槽位保留、不占骰） | `dice.pool=[1..6]`，`dice.one_per_hero=true`，`dice.allow_idle=false` | 默认（待确认：是否允许主动闲置） |
| Q2 | 双方全局行动顺序 | 12 步固定序列 `R1→L1→R2→L2→…→R6→L6`（同编号交替）；行动者死亡跳过（`SKIP_DEAD`） | `turn.global_order="interleave_by_slot"`，`turn.order_slots`（12 元素显式序列，改序即生效） | 默认（待确认） |
| Q3 | 顺位后是否用新目标骰点 | 是：`RETARGET` 后以新目标骰点重新判同点/点数倍率 | `target.retarget_recompare_dice=true` | 默认（待确认） |
| Q4 | 技能效果是否吃点数倍率/同点全部无效 | 伤害/治疗/护盾/增益/减益**全部**吃 `M_d`；同点**全部**无效（`CLASH` 最先短路，不消耗随机数） | `skill.scale_all_effects_by_dice=true`，`skill.clash_voids_all_effects=true`，`skill.scale_by_effect_type.*`（5 类细粒度开关，当前全 true） | 暂定（开关） |
| Q5 | 能量独立还是共享 | 每英雄独立；初始 0（第 1 回合开始即 +1）、每回合 +1、击杀者 +1、上限 10（单位 `energyMax` 可覆盖）；技能结算时扣 `energyCost`，普攻 0 | `energy.scope="per_hero"`，`initial=0`，`per_turn=1`，`kill_bonus=1`，`max=10` | 默认（待确认：队伍共享） |
| Q6 | 每回合行动次数 | 每英雄每回合 1 次行动：普攻或技能二选一；技能需能量足够（提交时校验） | `action.mode="one_of_two"` | 默认（待确认） |
| Q7 | 双抗公式 | `R_def = D/(D+100)`；physical 用 pDef、magic 用 mDef、true 无视（`R_def=0`） | `damage.defense_formula="def_over_def_plus_k"`，`damage.defense_k=100` | 默认（常数可调） |
| Q8 | 命中/闪避作用范围 | 仅伤害类判 `P_hit=clamp(hitRate-dodgeRate,0,1)`；未命中整个行动无效（`MISS`，含附带效果）；非伤害类必生效（但仍受同点/点数倍率约束） | `hit.apply_to="damage_only"`，`hit.miss_blocks_side_effects=true` | 默认（待确认） |
| Q9 | 辅助克制 | 辅助行全 1.0；完整 4×4 表与 GDD §2.2 一致（输出→守护 1.5、守护→先锋 1.5、先锋→输出 1.5、输出→先锋 0.5，其余 1.0） | `role_counter`（逐格可配） | 默认（待确认） |
| Q10 | Web 硬指标 | Compatibility/WebGL 2.0、单线程导出、1280×720 横屏基准；实测线上首帧 ~5.4s（代理）；包体 wasm 37.68MB + pck 7.93MB | `platform.web_threads=false`，`renderer="compatibility"`，`viewport=[1280,720]` | 硬指标待策划提供 |

## 2. 补齐定义（以已上线代码为准，逐条可溯源）

### 2.1 伤害取整与保底（GAP-2）

- 乘算链 `raw = B × M_d × M_c × K_crit × (1-R_def)`，**只在最终一步取整**，不逐段取整（`core/battle/DamageCalculator.gd:93-107`）。
- 当前取整：**floor 向下取整**；保底 `min_result=0`（即允许 0 伤害，无保底 1 点）。
- 取整后钳制：伤害先耗护盾再扣 HP，HP 钳制 `≥0`（`ActionResolver.gd:102-113`）；吸收口径见 §2.5。
- 非伤害效果同样最终 floor：治疗/护盾 `amount = floor(basePower × M_d)`；真实盾再乘 0.6 后**再次 floor**（`ActionResolver.gd:129,141`）。
- 开关：`damage.rounding`（floor/ceil/round/trunc）、`damage.min_result`。**待确认：是否保底 1 点伤害。**

### 2.2 30 回合上限与平局（GAP-3）

- `battle.max_rounds=30`。第 30 回合结算完毕后依次比较（`core/battle/TurnManager.gd:35-43`）：
  1. 存活人数多者胜；
  2. 总 HP 百分比高者胜，口径 = **全队当前 HP 之和 / 全队最大 HP 之和**（含死亡单位的 0 与 hp_max，`BattleState.total_hp_percent`，`battle.total_hp_percent_mode="sum_current_over_sum_max"`）；
  3. 仍相等（`is_equal_approx`）→ **DRAW**。
- 双方同回合互灭 → DRAW（全灭判定优先，`TurnManager.gd:29-30`）。
- 进度口径：**只有明确胜利（winner=R）才记录通关/星级/解锁；失败与 DRAW 均不动进度**（`platform/SaveService.gd:51-54`，M2-4 裁定）。
- 开关：`battle.tiebreakers`、`battle.final_draw="DRAW"`。**待确认：第三级判定是否用平局（备选：加时/其他指标）。**

### 2.3 目标死亡顺位是否回绕（GAP-1）

- **不回绕**：从原目标槽位 `+1` 起沿 `1→6` 升序找第一个存活；到 6 为止，**不回到 1**；无存活则行动无效（`INVALID: no_alive_target`）（`ActionResolver.gd:160-165`）。
- 顺位仅适用敌方目标（`target.retarget_applies_to="enemy_only"`）；顺位后按 Q3 用新目标骰点重比较，顺位后同点同样 `CLASH`。
- 开关：`target.retarget_wrap=false`。**待确认：是否允许 6→1 回绕。**

### 2.4 友方技能目标（GAP-4 / GAP-5）

- 治疗/护盾/增益 `targetSide="ally"`：准备阶段可指定任意**存活**友方（含自己），数据默认意图为施法者自身（`skill.support_default_self=true`）；减益/伤害 `targetSide="enemy"`。
- 友方目标同样有骰点：同点无效、吃 `M_d`（受 Q4 开关控制）；不判命中/暴击/防御。
- **友方目标在结算前死亡：不顺位，整个行动无效**（`INVALID: ally_target_dead`，`ActionResolver.gd:56-61`）；技能能量已在结算入口扣除（先扣能量后判目标存亡，能量不返还——当前如实口径，列入 §5 待确认）。
- 校验器强制 heal/shield/buff 必须 ally（`DataRepository.gd:139-140`）。
- **待确认：友方目标死亡是否顺位；先扣能量后判无效是否符合预期。**

### 2.5 护盾分类与吸收（已裁定 D-NUM-01 修订 / D-NUM-02，非待确认）

- 两种盾：普通 `shield` / 真实 `true_shield`，可并存；`shieldType` 缺省 normal，真实盾施加值 ×0.6 再 floor。
- 物理/法术：先耗普通盾 → 溢出耗真实盾 → 再扣 HP；真实伤害：**跳过普通盾**，仅真实盾吸收（`damage.true_damage_ignores_normal_shield=true`）。
- 持续回合各自取最大值、回合结束递减、到期清零（`BattleState.tick_end_of_round`）。
- 细则与算例：`docs/属性设定.md` §6/§9。**当前 6 英雄技能全部为普通盾**（真实盾技能分配待英雄落表裁定，TODO-GAP-N3）。

### 2.6 死亡英雄与骰池（TODO-Q1-2 的当前实现）

- 死亡英雄保留槽位与编号，不提交行动、不分配骰子；存活 k 人时从 6 枚骰中分 k 枚（互不重复），其余闲置（`BattleSession.validate_plan`）。
- 该行为已有测试覆盖并通过；如策划改判「死亡后骰池缩编」等，需另立任务。

### 2.7 星级与解锁（非 GDD 条款，M2-4 已上线行为）

- 胜利 1★ + 全员存活（6/6）再 +1★ + 快速通关（`end_round ≤ balance.stage_stars.fast_clear_round`）再 +1★；最佳星级只升不降；胜利解锁 `unlockAfter` 指向的下一关。
- `fast_clear_round` 属 balance 可调参数（本轮平衡调整对象，见 `docs/PLAYTEST_v0.2.md` §5）。

## 3. 结算管线（当前实现顺序，供校对）

```
同点短路 CLASH（不耗随机数）
→ M_d（2.0 / 0.5）
→ M_c（4×4 克制表）
→ 命中判定（仅伤害类；MISS 整个行动无效）
→ 暴击判定（critRate；K_crit=critDamage，默认 1.5）
→ 防御减伤 R_def = D/(D+100)（true 无视）
→ 乘算链 → floor 取整（min_result=0）
→ 护盾吸收（普通→真实；true 伤害跳过普通盾）
→ 扣 HP（钳 ≥0）→ 击杀（KILL + 击杀者能量 +1）
```

非伤害分支：同点短路 → `floor(basePower × M_d)` →（真实盾 ×0.6 再 floor）→ 施加治疗/护盾/增益/减益；不判命中/暴击/防御。

## 4. 配置开关清单（现行值一览）

| 文件 | 关键键 | 当前值 |
|---|---|---|
| `data/rules_config.json` | dice / turn / target / skill / energy / action / damage / shield / hit / role_counter / battle / platform / rng | 见 §1、§2 各表；`rng.mode="fixed"`，`rng.seed=20261223` |
| `data/ai_config.json` | `heuristic.search_mode` | `"coordinate"`（线上参谋实际模式）；`"exhaustive"` 为最优基准；权重 14 项 + threat 表全部可调 |
| `data/balance.json` | `stage_difficulty.*`、`stage_stars.fast_clear_round` | 首轮平衡调整对象（旧值→新值见 PLAYTEST §5） |
| `data/heroes.json` / `skills.json` / `enemies.json` / `stages.json` | 内容数值 | provisional-v0.2；本轮**不改**（任务限定只动 balance 与配置参数） |

## 5. 待策划确认表（确认前不得改动线上行为）

| 编号 | 事项 | 当前默认（已上线） | 备选 | 影响面 |
|---|---|---|---|---|
| C-Q1 | 是否允许主动闲置骰子/英雄不分配 | 不允许（全员存活必须 6 枚全用） | 允许闲置 | 校验器、AI、UI 锁定条件 |
| C-Q2 | 全局行动顺序 | 同编号交替 R1→L1→… | 先右后左等；`order_slots` 改序即生效 | 先手差（镜像实测见 PLAYTEST §4） |
| C-Q3 | 顺位后用新目标骰点 | 是 | 用原目标骰点 | 顺位收益 |
| C-Q4 | 技能效果吃 M_d / 同点全无效 | 全部吃、全部无效 | 按 5 类效果分别开关 | 辅助/守护强度（已留细粒度开关） |
| C-Q5 | 能量归属 | 每英雄独立 | 队伍共享 | 技能节奏、UI |
| C-Q6 | 每回合行动 | 普攻或技能二选一 | 各一次 | 战斗时长、爆发 |
| C-Q7 | 防御常数 K=100 | 100 | 调数值 | 全局伤害曲线 |
| C-Q8 | 未命中是否附带非伤害效果 | 整个行动无效 | 仍施加附带效果 | 命中率价值 |
| C-Q9 | 辅助克制 | 全 1.0 | 引入辅助克制环 | 阵容博弈 |
| C-Q10 | Web 硬指标（首屏/包体/内存/浏览器范围） | 未定；实测首帧 ~5.4s、包体 45.6MB | 提供指标后补平台验收与优化 | 字体子集化、导出排除截图等 |
| C-GAP1 | 顺位是否回绕 | 不回绕 | 6→1 回绕 | 残局收割效率 |
| C-GAP2 | 取整方式与保底 | floor、min_result=0（可 0 伤害） | round/ceil；保底 1 | 小点数伤害体验 |
| C-GAP3 | 30 回合第三级判定 | DRAW | 加时/其他指标 | 平局体验（当前失败面板文案含平局） |
| C-GAP5a | 友方目标死亡是否顺位 | 不顺位、行动无效 | 顺位到下一存活友方 | 治疗/护盾浪费 |
| C-GAP5b | 技能先扣能量后判目标死亡，能量不返还 | 不返还 | 返还 | 能量经济（实现口径如实登记） |
| C-N3 | 真实盾技能分配 | 6 英雄全部普通盾 | 指定英雄持真实盾（×0.6） | 反真伤手段（当前无真伤单位，暂无实际影响） |
| C-N4 | 中毒/冻结（属性设定 §11） | **未实现**，仅文档定案 | 另行下令实现 | 新效果类型，超出本轮范围 |

## 6. 与既有文档的差异登记（只登记，不擅改）

| 项 | 说明 |
|---|---|
| `docs/MVP_CONTENT.md` §1/§2 英雄/技能表 | 仍为 provisional-v0.1 旧数值；实际生效数据是 `data/heroes.json`/`skills.json` provisional-v0.2（数值以 JSON 为准）。文档表未回写，待内容定稿时一并更新 |
| `MVP_RULES.md` 引用 `docs/数值.md` | 该文件已更名为 `docs/属性设定.md`（v0.3 变更记录），引用路径未回写 |
| `rules_config.json.TODO` 数组 | 保留 Phase 0 的 TODO 原文；其中已裁定项（护盾）与仍待确认项以本稿 §5 为准 |
