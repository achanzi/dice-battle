# MVP 内容表 v0.1（M2-1）

> 来源：`docs/GDD.md`（v0.2）§2–§4、`docs/MVP_RULES.md`（v0.1）
> 生成日期：2026-12-23
> **全部数值标注 `provisional-v0.1`：占位初版，非最终平衡，后续可调整（改 JSON 即生效，不改代码）。**
> 英雄名单为 AI 自拟占位（GDD TODO-DATA），待总导演确认正式版。

---

## 1. 英雄表（6 名，覆盖输出/守护/辅助/先锋）

数值均为 provisional-v0.1。`critDamage` 全部 1.5（GDD 默认）；`energyMax` 全部 10（CFG.energy.max）。

| id | 名称 | role | subRole | hp | atk | pDef | mDef | critRate | hitRate | dodgeRate | basicSkillId | skillId | skillType |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---|---|---|
| hero_archer | 疾风射手 | 输出 | 射手 | 850 | 120 | 40 | 30 | 0.25 | 0.95 | 0.10 | basic_archer | skill_archer | physical |
| hero_mage | 奥术法师 | 输出 | 法师 | 780 | 135 | 25 | 60 | 0.20 | 0.90 | 0.05 | basic_mage | skill_mage | magic |
| hero_tank | 铁壁守卫 | 守护 | 肉盾 | 1400 | 70 | 120 | 80 | 0.05 | 0.85 | 0.00 | basic_tank | skill_tank | physical |
| hero_shield | 圣光护盾 | 守护 | 护盾 | 1200 | 65 | 90 | 110 | 0.05 | 0.85 | 0.00 | basic_shield | skill_shield | magic |
| hero_healer | 生命祭司 | 辅助 | 指挥 | 900 | 60 | 50 | 90 | 0.05 | 0.90 | 0.05 | basic_healer | skill_healer | magic |
| hero_vanguard | 破阵先锋 | 先锋 | 战士 | 1050 | 100 | 70 | 50 | 0.15 | 0.90 | 0.08 | basic_vanguard | skill_vanguard | physical |

## 2. 技能表（每英雄 1 普攻 + 1 主动技能）

字段：`effectType`（damage/heal/shield/buff/debuff）、`basePower`、`damageType`（physical/magic/true/none）、`energyCost`、`targetRule`、`targetSide`（enemy/ally）、`duration`（回合数，0=瞬发）。
治疗/护盾/增益按 MVP_RULES GAP-4：`targetSide="ally"`、`targetRule="any_ally"`（默认施法者自身，准备阶段可指定友方）；不判命中/暴击/防御减伤，吃点数倍率，同点无效。
buff/debuff 的效果字段：`stat`（作用属性）+ `modPercent`（百分比修正），`duration` 回合。

| id | 名称 | kind | effectType | basePower | damageType | energyCost | targetRule | targetSide | duration | 备注 |
|---|---|---|---|---:|---|---:|---|---|---:|---|
| basic_archer | 快速射击 | basic | damage | 1.0 | physical | 0 | any_enemy | enemy | 0 | basePower 为 atk 倍率 |
| basic_mage | 奥术弹 | basic | damage | 1.0 | magic | 0 | any_enemy | enemy | 0 | 同上 |
| basic_tank | 盾击 | basic | damage | 1.0 | physical | 0 | any_enemy | enemy | 0 | 同上 |
| basic_shield | 圣光击 | basic | damage | 1.0 | magic | 0 | any_enemy | enemy | 0 | 同上 |
| basic_healer | 杖击 | basic | damage | 1.0 | magic | 0 | any_enemy | enemy | 0 | 同上 |
| basic_vanguard | 突刺 | basic | damage | 1.0 | physical | 0 | any_enemy | enemy | 0 | 同上 |
| skill_archer | 穿云箭 | active | damage | 1.8 | physical | 3 | any_enemy | enemy | 0 | 高倍率单体 |
| skill_mage | 陨石术 | active | damage | 2.0 | magic | 4 | any_enemy | enemy | 0 | 高倍率单体 |
| skill_tank | 坚守壁垒 | active | shield | 250 | none | 3 | any_ally | ally | 2 | 护盾吸收伤害 |
| skill_shield | 圣光庇护 | active | shield | 200 | none | 2 | any_ally | ally | 2 | 护盾吸收伤害 |
| skill_healer | 生命祝福 | active | heal | 300 | none | 3 | any_ally | ally | 0 | 恢复 HP |
| skill_vanguard | 破胆怒吼 | active | debuff | 0.2 | none | 2 | any_enemy | enemy | 2 | stat=atk，modPercent=-0.2 |

> 说明：MVP 每英雄恰好 1 主动技能；buff 类型由字段结构支持（本批 6 英雄未含 buff 技能，结构已可表达，校验器接受 buff）。
> 普攻 `basePower` 语义 = atk 的倍率；主动伤害技能同为 atk 倍率；heal/shield 的 basePower 为绝对值。全部 provisional-v0.1。

## 3. 关卡表（3 关，不连续战斗）

敌方单位在 `enemies.json` 定义（结构同英雄），关卡引用 6 个敌方单位按站位 1–6。

| id | 名称 | 敌方阵容（站位 1→6） | 难度意图（provisional） |
|---|---|---|---|
| stage_01 | 第一章·哨站遭遇 | e_grunt, e_grunt, e_archer, e_brute, e_grunt, e_shaman | 教学：无克制压力 |
| stage_02 | 第二章·峡谷伏击 | e_vanguard, e_archer, e_mage, e_brute, e_shaman, e_grunt | 引入职位克制 |
| stage_03 | 第三章·敌军本阵 | e_elite_vanguard, e_elite_archer, e_elite_mage, e_elite_guard, e_shaman, e_brute | 精英数值压力 |

## 4. 敌方单位表（9 种）

全部 provisional-v0.1；`critDamage=1.5`、`energyMax=10`；敌方同样 1 普攻 + 1 技能（复用技能表或专属技能）。

| id | 名称 | role | hp | atk | pDef | mDef | critRate | hitRate | dodgeRate | basicSkillId | skillId |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| e_grunt | 敌军步卒 | 先锋 | 800 | 80 | 50 | 30 | 0.10 | 0.85 | 0.05 | basic_grunt | skill_grunt |
| e_archer | 敌军弓手 | 输出 | 700 | 95 | 30 | 25 | 0.20 | 0.90 | 0.08 | basic_archer | skill_archer |
| e_mage | 敌军术士 | 输出 | 650 | 110 | 20 | 50 | 0.15 | 0.85 | 0.05 | basic_mage | skill_mage |
| e_brute | 敌军重锤 | 守护 | 1100 | 60 | 90 | 60 | 0.05 | 0.80 | 0.00 | basic_tank | skill_tank |
| e_shaman | 敌军巫医 | 辅助 | 750 | 55 | 40 | 70 | 0.05 | 0.85 | 0.05 | basic_healer | skill_healer |
| e_vanguard | 敌军突击兵 | 先锋 | 900 | 90 | 60 | 40 | 0.12 | 0.88 | 0.06 | basic_grunt | skill_grunt |
| e_elite_vanguard | 精英破阵者 | 先锋 | 1150 | 110 | 80 | 55 | 0.15 | 0.90 | 0.08 | basic_grunt | skill_grunt |
| e_elite_archer | 精英狙击手 | 输出 | 850 | 130 | 45 | 35 | 0.25 | 0.95 | 0.10 | basic_archer | skill_archer |
| e_elite_mage | 精英咒术师 | 输出 | 800 | 145 | 30 | 70 | 0.20 | 0.90 | 0.05 | basic_mage | skill_mage |
| e_elite_guard | 精英铁卫 | 守护 | 1500 | 75 | 130 | 90 | 0.05 | 0.85 | 0.00 | basic_tank | skill_tank |

敌方专属技能：`basic_grunt`（damage 1.0 physical）、`skill_grunt`（damage 1.6 physical，cost 3）。

## 5. balance.json 范围

只放非规则数值（战斗规则冻结值在 rules_config.json，勿重复）：
- `stage_difficulty`：每关敌方成长系数（hp/atk 乘数），provisional-v0.1：stage_01=1.0，stage_02=1.05，stage_03=1.15。

## 6. 校验规则（DataRepository.validate_all 实施）

1. ID 唯一：heroes/enemies 各自内部、skills 内部、stages 内部；heroes 与 enemies ID 不得冲突。
2. 引用存在：hero/enemy 的 basicSkillId、skillId 必须在 skills 表；stage 的 enemy lineup 必须都在 enemies 表。
3. 每英雄/敌人恰好 1 普攻（kind=basic）+ 1 主动（kind=active），且与引用一致。
4. 关卡阵容恰好 6 个单位、站位 1–6 无重复。
5. 数值范围：hp>0、atk>0、pDef/mDef≥0、critRate/hitRate/dodgeRate∈[0,1]、critDamage≥1、energyMax>0；技能 basePower>0（debuff 用 modPercent≠0）、energyCost∈[0,energyMax]、普攻 energyCost=0、duration≥0。
6. 枚举合法：role∈{输出,守护,辅助,先锋}、damageType∈{physical,magic,true,none}、effectType∈{damage,heal,shield,buff,debuff}、targetSide∈{enemy,ally}；heal/shield/buff 必须 targetSide=ally（GAP-4）；damage 的 damageType≠none，非 damage 的 damageType=none。
7. 能量/倍率配置完整：rules_config 必含 energy.initial/per_turn/kill_bonus/max、damage 全键、role_counter 4×4。
8. 校验失败输出 `{ok:false, errors:[{id, reason}]}`，逐条报具体 ID 与原因。
