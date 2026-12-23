# 英雄阵容详细数据表 v0.2（40 名）

> 依据：`docs/GDD.md` v0.2（§2 战斗规则、§3 英雄属性字段表）、`data/rules_config.json`（冻结规则）、总导演补充的**肉盾/护盾永久设定**（见 §1.4）。
> 范围：4 种职位 × 10 名 = 40 名英雄；每英雄 1 普攻 + 1 主动技能 = 80 条技能。
> 状态：**设计方案，尚未落表**。工程数据文件 `data/heroes.json`、`data/skills.json` 为 `provisional-v0.2` 占位版（6 名代表英雄，已落表），本表 40 人数据与之独立。
> 口径：全部数值为初版，落在同一标尺上，需落表后经 1000 场模拟（A15）微调；技能 `basePower`/`stat`/`modPercent` 为初版配置值，字段命名对齐现有 `skills.json` schema。
> v0.2 变更：按肉盾/护盾永久设定复核并重排守护职位 10 人（5 肉盾 + 5 护盾），同步调整相关技能的主导效果，详见 §1.4 与 §3、§7.2。

## 目录

1. [字段口径与全局默认](#1-字段口径与全局默认)
2. [输出 Output（10 名）](#2-输出-output10-名)
3. [守护 Guard（10 名）](#3-守护-guard10-名)
4. [辅助 Support（10 名）](#4-辅助-support10-名)
5. [先锋 Vanguard（10 名）](#5-先锋-vanguard10-名)
6. [普攻明细（40 条）](#6-普攻明细40-条)
7. [主动技能明细（40 条）](#7-主动技能明细40-条)

---

## 1. 字段口径与全局默认

### 1.1 英雄属性字段（GDD §3 全字段）

| 字段 | 含义 | 单位/取值 |
|---|---|---|
| `id` | 英雄唯一 ID | string |
| `name` | 名称 | string |
| `role` | 职位 | 输出 / 守护 / 辅助 / 先锋 |
| `subRole` | 细分定位 | 射手/法师/刺客/肉盾/护盾/指挥/增益/减益/战士 |
| `hp` | 最大生命 | int |
| `atk` | 基础攻击 | int；damage 类技能 `basePower` 为 `atk` 倍率 |
| `pDef` | 物理防御 | int；减伤 `D/(D+100)` |
| `mDef` | 魔法防御 | int；减伤 `D/(D+100)` |
| `critRate` | 暴击率 | float |
| `critDamage` | 暴击伤害倍率 | 全英雄默认 `1.5`（CFG） |
| `hitRate` | 命中率 | float；`P_hit = clamp(命中率−闪避率, 0, 1)` |
| `dodgeRate` | 闪避率 | float |
| `energy` | 当前能量 | 初始 `0`（CFG.energy.initial） |
| `energyMax` | 能量上限 | 全英雄默认 `10`（CFG.energy.max） |
| `basicSkillId` | 普攻技能 ID | 关联 §6 普攻表 |
| `skillId` | 主动技能 ID | 关联 §7 主动技能表 |
| `skillType` | 主动技能伤害类型 | physical / magic / true（真实伤害无视双抗） |
| `energyCost` | 主动技能能量消耗 | int；普攻恒为 0 |
| `targetRule` | 主动技能目标侧 | enemy / ally / self |

### 1.2 全局数值标尺

| 职位 | HP | ATK | 双抗 | 暴击率 | 命中率 | 闪避率 | 技能耗能 |
|---|---|---|---|---|---|---|---|
| 输出 | 900~1150 | 150~210 | 30~55 | 0.18~0.40 | 0.90~1.00 | 0.05~0.15 | 3~5 |
| 守护 | 1600~2100 | 80~115 | 110~160 | 0.05~0.12 | 0.85~0.95 | 0.02~0.08 | 3~5 |
| 辅助 | 1100~1400 | 85~120 | 65~95 | 0.08~0.15 | 0.95~1.00 | 0.08~0.15 | 3~4 |
| 先锋 | 1300~1650 | 120~160 | 65~105 | 0.12~0.22 | 0.90~0.98 | 0.12~0.22 | 3~5 |

### 1.3 技能表字段口径（对齐现有 `skills.json`）

| 字段 | 含义 |
|---|---|
| `kind` | `basic`（普攻）/ `active`（主动技能） |
| `effectType` | `damage` / `heal` / `shield` / `buff` / `debuff` |
| `basePower` | damage 为 `atk` 倍率；heal/shield 为绝对值；buff/debuff 为 0 |
| `damageType` | physical / magic / true / none |
| `targetRule` | any_enemy / any_ally / self |
| `targetSide` | enemy / ally / self |
| `duration` | 持续回合数，0 表示瞬发 |
| `stat` + `modPercent` | buff/debuff 作用属性与百分比（如 `atk` + `-0.2`） |
| 作用范围 | 单体 / 全体 / 自身（"全体"为待确认范围，落表时需扩展 `targetRule` 枚举） |
| 效果说明 | 设计意图，供实现与测试参考 |

> 注：全部技能默认 `scaleByDice = true`、同点全部无效（Q4 暂定配置开关）；多段/复合效果在「效果说明」列标注，落表时按 `skills.json` 的 `effects` 数组结构拆分。

### 1.4 肉盾 / 护盾子定位永久设定（总导演裁定 2026-12-23）

> **永久设定**，后续新增或复核英雄一律遵循；边界按**主导效果**划分。

| subRole | 定义 | 主导效果判定 |
|---|---|---|
| **肉盾** | 具备回血（heal）技能，或技能能让自身血量厚、能增加双抗（物理防御 `pDef` + 法术防御 `mDef`）的英雄 | 以「回血 / 加双抗 / 高血量」为主；**自身护盾视为肉盾的附带手段**，不改变肉盾归属 |
| **护盾** | 能给队友加伤害抵消护盾、给自己加护盾，或吸引对方攻击来达到保护队友技能的英雄 | 以给队友或自身套「伤害抵消护盾」（`shield`）为主 |

判定细则：
1. 一个英雄同时带护盾与回血/加双抗时，看**技能主导效果**归类；自身护盾只是肉盾的附带手段。
2. 「吸引对方攻击」在当前引擎（`core/battle/ActionResolver.gd`）尚无嘲讽/强制改目标机制，仅作设定描述；保护队友当前通过给队友套伤害抵消护盾间接体现，嘲讽逻辑留待后续扩展。
3. 据此复核守护职位 10 人，重排为 **5 肉盾 + 5 护盾**（见 §3、§7.2）。

---

## 2. 输出 Output（10 名）

**群体定位**：核心伤害来源，克制守护（1.5），打先锋被抑制（0.5），双抗与 HP 最低。优先配 5/6 骰点，站位宜 4~6 号后手收割。

| id | name | role | subRole | hp | atk | pDef | mDef | critRate | critDamage | hitRate | dodgeRate | energy | energyMax | basicSkillId | skillId | skillType | energyCost | targetRule |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---|---:|---|
| out_01 | 破阵·烬 | 输出 | 射手 | 980 | 195 | 40 | 35 | 0.30 | 1.5 | 0.95 | 0.08 | 0 | 10 | basic_out_01 | sk_out_01 | physical | 4 | enemy |
| out_02 | 霜语·璃 | 输出 | 法师 | 950 | 175 | 32 | 50 | 0.22 | 1.5 | 0.96 | 0.10 | 0 | 10 | basic_out_02 | sk_out_02 | magic | 4 | enemy |
| out_03 | 影刃·夜 | 输出 | 刺客 | 900 | 205 | 30 | 30 | 0.40 | 1.5 | 0.92 | 0.14 | 0 | 10 | basic_out_03 | sk_out_03 | true | 5 | enemy |
| out_04 | 烈阳·昴 | 输出 | 射手 | 1050 | 168 | 45 | 40 | 0.24 | 1.5 | 1.00 | 0.08 | 0 | 10 | basic_out_04 | sk_out_04 | physical | 3 | enemy |
| out_05 | 雷鸣·铮 | 输出 | 法师 | 960 | 182 | 35 | 48 | 0.32 | 1.5 | 0.98 | 0.06 | 0 | 10 | basic_out_05 | sk_out_05 | magic | 4 | enemy |
| out_06 | 蚀骨·幽 | 输出 | 法师 | 1020 | 160 | 38 | 52 | 0.18 | 1.5 | 0.97 | 0.09 | 0 | 10 | basic_out_06 | sk_out_06 | magic | 4 | enemy |
| out_07 | 穿云·翎 | 输出 | 射手 | 1080 | 158 | 42 | 45 | 0.20 | 1.5 | 0.94 | 0.15 | 0 | 10 | basic_out_07 | sk_out_07 | physical | 4 | enemy |
| out_08 | 赤焰·焱 | 输出 | 法师 | 920 | 155 | 30 | 42 | 0.25 | 1.5 | 0.95 | 0.07 | 0 | 10 | basic_out_08 | sk_out_08 | magic | 3 | enemy |
| out_09 | 断岳·磐 | 输出 | 射手 | 1150 | 210 | 50 | 38 | 0.20 | 1.5 | 0.90 | 0.05 | 0 | 10 | basic_out_09 | sk_out_09 | physical | 5 | enemy |
| out_10 | 星陨·澜 | 输出 | 法师 | 1000 | 165 | 40 | 55 | 0.18 | 1.5 | 1.00 | 0.06 | 0 | 10 | basic_out_10 | sk_out_10 | true | 5 | enemy |

---

## 3. 守护 Guard（10 名）

**群体定位**：前排承伤与护盾核心，克制先锋（1.5），被输出克制（输出打守护 1.5），怕真实伤害与破防。按 §1.4 永久设定重排为 **5 肉盾（回血 / 加双抗 / 高血量为主，自身护盾仅附带）+ 5 护盾（套伤害抵消盾为主）**：肉盾=磐石·岳、玄龟·冥、铁壁·刚、镇岳·重、玄铁·铸；护盾=圣盾·辉、灵盾·汐、花岗·垠、不动·禅、壁垒·城。宜 1~3 号先手铺盾/加抗，骰点 1~4 为主（护盾吃点数倍率，需权衡强度）。

| id | name | role | subRole | hp | atk | pDef | mDef | critRate | critDamage | hitRate | dodgeRate | energy | energyMax | basicSkillId | skillId | skillType | energyCost | targetRule |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---|---:|---|
| grd_01 | 磐石·岳 | 守护 | 肉盾 | 1950 | 95 | 155 | 120 | 0.08 | 1.5 | 0.90 | 0.03 | 0 | 10 | basic_grd_01 | sk_grd_01 | physical | 4 | self |
| grd_02 | 玄龟·冥 | 守护 | 肉盾 | 1900 | 88 | 120 | 155 | 0.06 | 1.5 | 0.88 | 0.03 | 0 | 10 | basic_grd_02 | sk_grd_02 | magic | 4 | self |
| grd_03 | 圣盾·辉 | 守护 | 护盾 | 1700 | 90 | 125 | 130 | 0.08 | 1.5 | 0.92 | 0.05 | 0 | 10 | basic_grd_03 | sk_grd_03 | physical | 4 | ally |
| grd_04 | 铁壁·刚 | 守护 | 肉盾 | 1850 | 115 | 145 | 115 | 0.10 | 1.5 | 0.93 | 0.04 | 0 | 10 | basic_grd_04 | sk_grd_04 | physical | 4 | enemy |
| grd_05 | 镇岳·重 | 守护 | 肉盾 | 2100 | 82 | 150 | 145 | 0.05 | 1.5 | 0.85 | 0.02 | 0 | 10 | basic_grd_05 | sk_grd_05 | physical | 4 | self |
| grd_06 | 灵盾·汐 | 守护 | 护盾 | 1650 | 92 | 115 | 125 | 0.07 | 1.5 | 0.94 | 0.07 | 0 | 10 | basic_grd_06 | sk_grd_06 | magic | 3 | ally |
| grd_07 | 玄铁·铸 | 守护 | 肉盾 | 1800 | 100 | 135 | 135 | 0.08 | 1.5 | 0.90 | 0.04 | 0 | 10 | basic_grd_07 | sk_grd_07 | physical | 4 | self |
| grd_08 | 花岗·垠 | 守护 | 护盾 | 1750 | 85 | 130 | 118 | 0.06 | 1.5 | 0.89 | 0.03 | 0 | 10 | basic_grd_08 | sk_grd_08 | physical | 3 | self |
| grd_09 | 不动·禅 | 守护 | 护盾 | 1600 | 105 | 112 | 110 | 0.12 | 1.5 | 0.95 | 0.08 | 0 | 10 | basic_grd_09 | sk_grd_09 | physical | 4 | self |
| grd_10 | 壁垒·城 | 守护 | 护盾 | 1750 | 95 | 130 | 140 | 0.07 | 1.5 | 0.91 | 0.04 | 0 | 10 | basic_grd_10 | sk_grd_10 | magic | 5 | ally |

---

## 4. 辅助 Support（10 名）

**群体定位**：全克制 1.0、无短板，提供增益/减益/治疗/护盾与骰点调度。技能同样吃点数倍率且同点无效——给高骰点=强效果但抢输出爆发，给低骰点=效果减半，是核心博弈点。

| id | name | role | subRole | hp | atk | pDef | mDef | critRate | critDamage | hitRate | dodgeRate | energy | energyMax | basicSkillId | skillId | skillType | energyCost | targetRule |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---|---:|---|
| sup_01 | 回春·芷 | 辅助 | 增益 | 1200 | 90 | 70 | 85 | 0.10 | 1.5 | 0.98 | 0.10 | 0 | 10 | basic_sup_01 | sk_sup_01 | magic | 3 | ally |
| sup_02 | 甘露·霖 | 辅助 | 增益 | 1250 | 88 | 75 | 90 | 0.08 | 1.5 | 0.96 | 0.09 | 0 | 10 | basic_sup_02 | sk_sup_02 | magic | 4 | ally |
| sup_03 | 号令·衡 | 辅助 | 指挥 | 1350 | 105 | 80 | 78 | 0.12 | 1.5 | 0.97 | 0.08 | 0 | 10 | basic_sup_03 | sk_sup_03 | physical | 4 | ally |
| sup_04 | 明眸·瞳 | 辅助 | 指挥 | 1150 | 95 | 68 | 82 | 0.14 | 1.5 | 1.00 | 0.12 | 0 | 10 | basic_sup_04 | sk_sup_04 | magic | 4 | ally |
| sup_05 | 疾风·飒 | 辅助 | 增益 | 1180 | 100 | 72 | 76 | 0.12 | 1.5 | 0.96 | 0.15 | 0 | 10 | basic_sup_05 | sk_sup_05 | physical | 3 | ally |
| sup_06 | 蚀心·魅 | 辅助 | 减益 | 1120 | 115 | 65 | 88 | 0.15 | 1.5 | 0.99 | 0.11 | 0 | 10 | basic_sup_06 | sk_sup_06 | magic | 4 | enemy |
| sup_07 | 破绽·窥 | 辅助 | 减益 | 1100 | 120 | 66 | 80 | 0.13 | 1.5 | 1.00 | 0.10 | 0 | 10 | basic_sup_07 | sk_sup_07 | magic | 4 | enemy |
| sup_08 | 聚能·枢 | 辅助 | 指挥 | 1400 | 92 | 85 | 90 | 0.09 | 1.5 | 0.95 | 0.08 | 0 | 10 | basic_sup_08 | sk_sup_08 | physical | 3 | ally |
| sup_09 | 净衡·澄 | 辅助 | 增益 | 1280 | 88 | 78 | 92 | 0.08 | 1.5 | 0.97 | 0.10 | 0 | 10 | basic_sup_09 | sk_sup_09 | magic | 3 | ally |
| sup_10 | 挽歌·弦 | 辅助 | 减益 | 1150 | 110 | 70 | 85 | 0.12 | 1.5 | 0.98 | 0.12 | 0 | 10 | basic_sup_10 | sk_sup_10 | magic | 4 | enemy |

---

## 5. 先锋 Vanguard（10 名）

**群体定位**：高机动突进，克制输出（1.5），打守护无优势且被守护克制（守护打先锋 1.5）。核心是用高骰点 + 克制倍率（`1.5×2.0=3.0`）快速点杀输出，宜 1~3 号先手位。

| id | name | role | subRole | hp | atk | pDef | mDef | critRate | critDamage | hitRate | dodgeRate | energy | energyMax | basicSkillId | skillId | skillType | energyCost | targetRule |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---|---:|---|
| van_01 | 疾锋·岚 | 先锋 | 战士 | 1400 | 145 | 85 | 75 | 0.16 | 1.5 | 0.95 | 0.18 | 0 | 10 | basic_van_01 | sk_van_01 | physical | 4 | enemy |
| van_02 | 破晓·戈 | 先锋 | 战士 | 1500 | 160 | 95 | 80 | 0.18 | 1.5 | 0.94 | 0.14 | 0 | 10 | basic_van_02 | sk_van_02 | physical | 5 | enemy |
| van_03 | 影袭·溯 | 先锋 | 刺客 | 1320 | 152 | 72 | 70 | 0.22 | 1.5 | 0.92 | 0.20 | 0 | 10 | basic_van_03 | sk_van_03 | physical | 4 | enemy |
| van_04 | 铁骑·骁 | 先锋 | 战士 | 1650 | 130 | 105 | 90 | 0.12 | 1.5 | 0.93 | 0.12 | 0 | 10 | basic_van_04 | sk_van_04 | physical | 4 | enemy |
| van_05 | 逐风·驰 | 先锋 | 刺客 | 1300 | 138 | 75 | 72 | 0.18 | 1.5 | 0.96 | 0.22 | 0 | 10 | basic_van_05 | sk_van_05 | physical | 3 | enemy |
| van_06 | 裂阵·锋 | 先锋 | 战士 | 1480 | 142 | 90 | 85 | 0.15 | 1.5 | 0.95 | 0.14 | 0 | 10 | basic_van_06 | sk_van_06 | physical | 4 | enemy |
| van_07 | 赤兔·奔 | 先锋 | 战士 | 1350 | 128 | 80 | 78 | 0.14 | 1.5 | 0.94 | 0.17 | 0 | 10 | basic_van_07 | sk_van_07 | physical | 3 | enemy |
| van_08 | 沉沙·戟 | 先锋 | 战士 | 1600 | 155 | 100 | 88 | 0.14 | 1.5 | 0.90 | 0.12 | 0 | 10 | basic_van_08 | sk_van_08 | physical | 5 | enemy |
| van_09 | 夜叉·刹 | 先锋 | 刺客 | 1340 | 140 | 78 | 82 | 0.20 | 1.5 | 0.98 | 0.16 | 0 | 10 | basic_van_09 | sk_van_09 | true | 5 | enemy |
| van_10 | 群狼·啸 | 先锋 | 战士 | 1520 | 122 | 92 | 95 | 0.12 | 1.5 | 0.97 | 0.13 | 0 | 10 | basic_van_10 | sk_van_10 | physical | 4 | enemy |

---

## 6. 普攻明细（40 条）

全部普攻：`kind=basic`、`effectType=damage`、`basePower=1.0`、`energyCost=0`、`targetRule=any_enemy`、`targetSide=enemy`、`duration=0`。

| id | name | 归属英雄 | damageType | 说明 |
|---|---|---|---|---|
| basic_out_01 | 速射 | out_01 破阵·烬 | physical | 物理单体 |
| basic_out_02 | 霜箭 | out_02 霜语·璃 | magic | 魔法单体 |
| basic_out_03 | 短刃 | out_03 影刃·夜 | physical | 物理单体（主动技能为真伤） |
| basic_out_04 | 点射 | out_04 烈阳·昴 | physical | 物理单体 |
| basic_out_05 | 电击 | out_05 雷鸣·铮 | magic | 魔法单体 |
| basic_out_06 | 蚀弹 | out_06 蚀骨·幽 | magic | 魔法单体 |
| basic_out_07 | 平射 | out_07 穿云·翎 | physical | 物理单体 |
| basic_out_08 | 火苗 | out_08 赤焰·焱 | magic | 魔法单体 |
| basic_out_09 | 重矢 | out_09 断岳·磐 | physical | 物理单体 |
| basic_out_10 | 星屑 | out_10 星陨·澜 | magic | 魔法单体（主动技能为真伤） |
| basic_grd_01 | 盾击 | grd_01 磐石·岳 | physical | 物理单体 |
| basic_grd_02 | 甲撞 | grd_02 玄龟·冥 | physical | 物理单体（主动技能为魔法） |
| basic_grd_03 | 光击 | grd_03 圣盾·辉 | physical | 物理单体 |
| basic_grd_04 | 重盾 | grd_04 铁壁·刚 | physical | 物理单体 |
| basic_grd_05 | 压击 | grd_05 镇岳·重 | physical | 物理单体 |
| basic_grd_06 | 水击 | grd_06 灵盾·汐 | magic | 魔法单体 |
| basic_grd_07 | 铁拳 | grd_07 玄铁·铸 | physical | 物理单体 |
| basic_grd_08 | 砾击 | grd_08 花岗·垠 | physical | 物理单体 |
| basic_grd_09 | 禅杖 | grd_09 不动·禅 | physical | 物理单体 |
| basic_grd_10 | 城击 | grd_10 壁垒·城 | physical | 物理单体（主动技能为魔法） |
| basic_sup_01 | 灵光 | sup_01 回春·芷 | magic | 魔法单体 |
| basic_sup_02 | 露弹 | sup_02 甘露·霖 | magic | 魔法单体 |
| basic_sup_03 | 令旗 | sup_03 号令·衡 | physical | 物理单体 |
| basic_sup_04 | 目光 | sup_04 明眸·瞳 | magic | 魔法单体 |
| basic_sup_05 | 风刃 | sup_05 疾风·飒 | physical | 物理单体 |
| basic_sup_06 | 魅弹 | sup_06 蚀心·魅 | magic | 魔法单体 |
| basic_sup_07 | 窥刺 | sup_07 破绽·窥 | magic | 魔法单体 |
| basic_sup_08 | 枢击 | sup_08 聚能·枢 | physical | 物理单体 |
| basic_sup_09 | 澄光 | sup_09 净衡·澄 | magic | 魔法单体 |
| basic_sup_10 | 弦音 | sup_10 挽歌·弦 | magic | 魔法单体 |
| basic_van_01 | 疾斩 | van_01 疾锋·岚 | physical | 物理单体 |
| basic_van_02 | 破斩 | van_02 破晓·戈 | physical | 物理单体 |
| basic_van_03 | 影刃 | van_03 影袭·溯 | physical | 物理单体 |
| basic_van_04 | 骑枪 | van_04 铁骑·骁 | physical | 物理单体 |
| basic_van_05 | 风刺 | van_05 逐风·驰 | physical | 物理单体 |
| basic_van_06 | 裂斩 | van_06 裂阵·锋 | physical | 物理单体 |
| basic_van_07 | 奔刺 | van_07 赤兔·奔 | physical | 物理单体 |
| basic_van_08 | 戟击 | van_08 沉沙·戟 | physical | 物理单体 |
| basic_van_09 | 叉刺 | van_09 夜叉·刹 | physical | 物理单体（主动技能为真伤） |
| basic_van_10 | 狼牙 | van_10 群狼·啸 | physical | 物理单体 |

---

## 7. 主动技能明细（40 条）

`kind=active`；`stat`/`modPercent` 仅在 buff/debuff 行填写；复合效果见「效果说明」，落表时按 `effects` 数组拆分。

### 7.1 输出

| id | name | effectType | basePower | damageType | energyCost | targetRule | targetSide | duration | stat | modPercent | 作用范围 | 效果说明 |
|---|---|---|---:|---|---:|---|---|---:|---|---|---|---|
| sk_out_01 | 贯甲箭 | damage | 2.0 | physical | 4 | any_enemy | enemy | 2 | pDef | -0.2 | 单体 | 高额物理单体 + 降目标物防 debuff，克守护特化 |
| sk_out_02 | 霜爆 | damage | 1.1 | magic | 4 | any_enemy | enemy | 0 |  |  | 全体 | 魔法伤害作用于敌方群体，压血线、制造顺位 |
| sk_out_03 | 绝命刺 | damage | 2.2 | true | 5 | any_enemy | enemy | 0 |  |  | 单体 | 真实伤害单体，对低 HP 目标伤害显著提升（斩杀） |
| sk_out_04 | 灼日连射 | damage | 0.7 | physical | 3 | any_enemy | enemy | 0 |  |  | 单体 | 3 段物理，分散同点/顺位打断风险，高命中稳定 |
| sk_out_05 | 落雷 | damage | 2.0 | magic | 4 | any_enemy | enemy | 2 | hitRate | 0.15 | 单体 | 高暴击魔法单体 + 自身命中提升 buff（点杀后排） |
| sk_out_06 | 腐蚀 | damage | 1.4 | magic | 4 | any_enemy | enemy | 2 | pDef,mDef | -0.2 | 单体 | 魔法伤害 + 降目标双抗 debuff（破防辅助输出） |
| sk_out_07 | 穿云箭 | damage | 1.8 | physical | 4 | any_enemy | enemy | 2 | dodgeRate | 0.15 | 单体 | 物理单体 + 自身闪避提升 buff（生存型输出） |
| sk_out_08 | 火星 | damage | 1.6 | magic | 3 | any_enemy | enemy | 0 |  |  | 单体 | 低费魔法单体，能量效率型 |
| sk_out_09 | 崩山炮 | damage | 2.6 | physical | 5 | any_enemy | enemy | 0 |  |  | 单体 | 最高基础物理单体，配 6 骰点一击破守护 |
| sk_out_10 | 星陨 | damage | 2.0 | true | 5 | any_enemy | enemy | 0 |  |  | 单体 | 真实伤害无视双抗，反坦克特种兵 |

### 7.2 守护

| id | name | effectType | basePower | damageType | energyCost | targetRule | targetSide | duration | stat | modPercent | 作用范围 | 效果说明 |
|---|---|---|---:|---|---:|---|---|---:|---|---|---|---|
| sk_grd_01 | 磐石壁 | buff | 0 | none | 4 | self | self | 2 | pDef,mDef | 0.2 | 自身 | 双抗提升 buff（主，物防向）+ 自身护盾 300 附带；肉盾（加双抗主导，1950 高血量） |
| sk_grd_02 | 玄甲 | buff | 0 | none | 4 | self | self | 2 | pDef,mDef | 0.2 | 自身 | 双抗提升 buff（主，法防向）+ 自身护盾 300 附带；肉盾（加双抗主导，1900 高血量） |
| sk_grd_03 | 庇护光环 | shield | 180 | none | 4 | any_ally | ally | 2 |  |  | 全体 | 全体友方伤害抵消护盾（主），护盾（保护队友） |
| sk_grd_04 | 荆棘反震 | buff | 0 | none | 4 | self | self | 2 | pDef,mDef | 0.2 | 自身 | 双抗提升/减伤 buff（主）+ 反震伤害 1.5 附带；肉盾（加双抗主导） |
| sk_grd_05 | 磐踞 | heal | 300 | none | 4 | self | self | 0 |  |  | 自身 | 自身回血 300（主）+ 自身护盾 200 附带；肉盾（回血主导，2100 最高血量） |
| sk_grd_06 | 潮汐护 | shield | 220 | none | 3 | any_ally | ally | 2 |  |  | 单体 | 单体友方护盾（主）+ 小额治疗 100 附带；护盾（点保护脆皮） |
| sk_grd_07 | 铁骨 | buff | 0 | none | 4 | self | self | 2 | pDef,mDef | 0.2 | 自身 | 双抗双提升 buff（主）+ 护盾 200 附带；肉盾（加双抗主导，全能坦） |
| sk_grd_08 | 垒石 | shield | 220 | none | 3 | self | self | 2 |  |  | 自身 | 低费自身伤害抵消护盾（主）；护盾（给自己加护盾） |
| sk_grd_09 | 不动身 | shield | 180 | none | 4 | self | self | 2 | dodgeRate | 0.2 | 自身 | 自身伤害抵消护盾（主）+ 闪避提升 0.2 附带；护盾（给自己加护盾） |
| sk_grd_10 | 城垣 | shield | 160 | none | 5 | any_ally | ally | 2 |  |  | 全体 | 全体护盾（主）+ 降敌方攻击 0.15 debuff 附带；护盾（保护队友） |

> 肉盾/护盾定位判定遵循 §1.4 永久设定：上表 `effectType` 为**主导效果**，附带效果在「效果说明」列标注，落表时按 `skills.json` 的 `effects` 数组结构拆分；肉盾的「自身护盾」作为附带手段，不改变其肉盾归属。

### 7.3 辅助

| id | name | effectType | basePower | damageType | energyCost | targetRule | targetSide | duration | stat | modPercent | 作用范围 | 效果说明 |
|---|---|---|---:|---|---:|---|---|---:|---|---|---|---|
| sk_sup_01 | 回春术 | heal | 320 | none | 3 | any_ally | ally | 0 |  |  | 单体 | 治疗单友方，目标 HP 越低治疗量越高（主治疗） |
| sk_sup_02 | 甘霖 | heal | 150 | none | 4 | any_ally | ally | 0 |  |  | 全体 | 全体友方小额治疗，群体续航 |
| sk_sup_03 | 战意号令 | buff | 0 | none | 4 | any_ally | ally | 2 | atk | 0.2 | 全体 | 全体友方攻击提升，增伤指挥 |
| sk_sup_04 | 洞察 | buff | 0 | none | 4 | any_ally | ally | 2 | hitRate,critRate | 0.15,0.10 | 单体 | 友方命中 +15%、暴击 +10% 提升，放大高暴击输出 |
| sk_sup_05 | 疾风步 | buff | 0 | none | 3 | any_ally | ally | 2 | dodgeRate | 0.2 | 单体 | 友方闪避提升，保生存 |
| sk_sup_06 | 魅惑 | debuff | 0 | none | 4 | any_enemy | enemy | 2 | atk,hitRate | -0.2,-0.15 | 单体 | 降目标攻击与命中，削弱敌方输出 |
| sk_sup_07 | 窥破 | debuff | 0 | none | 4 | any_enemy | enemy | 2 | pDef,mDef | -0.2 | 单体 | 降目标双抗，配合输出破防 |
| sk_sup_08 | 协同 | buff | 0 | none | 3 | any_ally | ally | 2 | atk,hitRate | 0.10,0.10 | 全体 | 全体友方攻击与命中小幅提升，低费群体增益枢纽 |
| sk_sup_09 | 澄明盾 | shield | 200 | none | 3 | any_ally | ally | 2 | hitRate | 0.10 | 单体 | 单友方护盾 + 命中提升 buff（复合），保护+增益 |
| sk_sup_10 | 挽歌 | debuff | 0 | none | 4 | any_enemy | enemy | 2 | critRate,dodgeRate | -0.15,-0.15 | 单体 | 降目标暴击率与闪避率，压制爆发与闪避坦 |

### 7.4 先锋

| id | name | effectType | basePower | damageType | energyCost | targetRule | targetSide | duration | stat | modPercent | 作用范围 | 效果说明 |
|---|---|---|---:|---|---:|---|---|---:|---|---|---|---|
| sk_van_01 | 疾锋斩 | damage | 1.8 | physical | 4 | any_enemy | enemy | 2 | dodgeRate | 0.15 | 单体 | 物理单体 + 自身闪避提升 buff，切后排 |
| sk_van_02 | 破晓突 | damage | 2.4 | physical | 5 | any_enemy | enemy | 0 |  |  | 单体 | 先锋最高基础物理单体，配 6 骰点点杀输出 |
| sk_van_03 | 影袭 | damage | 1.9 | physical | 4 | any_enemy | enemy | 2 | critRate | 0.15 | 单体 | 高暴击物理单体 + 自身暴击提升 buff |
| sk_van_04 | 冲锋 | damage | 1.7 | physical | 4 | any_enemy | enemy | 2 |  |  | 单体 | 物理单体 + 自身护盾 200（复合），半坦先锋 |
| sk_van_05 | 逐风 | damage | 0.8 | physical | 3 | any_enemy | enemy | 2 | dodgeRate | 0.15 | 单体 | 3 段物理 + 自身闪避提升 buff，高闪避连击 |
| sk_van_06 | 裂阵 | damage | 1.7 | physical | 4 | any_enemy | enemy | 2 | pDef | -0.2 | 单体 | 物理伤害 + 降目标物防 debuff，撕开守护防线 |
| sk_van_07 | 奔袭 | damage | 1.6 | physical | 3 | any_enemy | enemy | 0 |  |  | 单体 | 低费物理单体，高频突进 |
| sk_van_08 | 沉沙击 | damage | 2.2 | physical | 5 | any_enemy | enemy | 2 | atk | 0.15 | 单体 | 高基础物理 + 自身攻击提升 buff，蓄力重击 |
| sk_van_09 | 修罗 | damage | 2.0 | true | 5 | any_enemy | enemy | 0 |  |  | 单体 | 真实伤害无视双抗，特种点杀 |
| sk_van_10 | 狼啸 | damage | 0.9 | physical | 4 | any_enemy | enemy | 2 | atk | 0.15 | 全体 | 物理群体小额 + 自身攻击提升 buff（复合），开团压血 |

---

## 附：数据一致性自检

- **数量**：4 职位 × 10 = 40 名英雄；普攻 40 条 + 主动技能 40 条 = 80 条；`basicSkillId`/`skillId` 与技能表 ID 一一对应。
- **字段完整**：每张属性表列全 GDD §3 的 18 项字段（含 `role`/`critDamage`/`energy`/`energyMax`）。
- **口径一致**：克制环、能量制、同点无效、站位顺位均遵循 `data/rules_config.json`；技能字段命名对齐现有 `skills.json`。
- **永久设定符合**：守护职位 10 人按 §1.4 肉盾/护盾永久设定重排为 5 肉盾 + 5 护盾，每名英雄技能主导效果与其 `subRole` 一致（肉盾=加双抗/回血为主，护盾=伤害抵消盾为主）。
- **未改动工程数据**：本文件独立存放于 `docs/`，`data/heroes.json` 与 `data/skills.json` 保持 `provisional-v0.2` 占位版（6 名代表英雄）不变。
