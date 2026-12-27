# Turn-Based Dice Battle（暂定名）

骰点驱动的回合制对战 MVP。6 名英雄 × 3 章关卡，骰子分配 → 锁定回合 → 逐条结算回放；
通关解锁下一章、星级评价、进度存档。**Web 为第一优先平台**（GDD T7）。

- 线上试玩：**<https://achanzi.github.io/dice-battle/>**
- 设计权威：`.codebuddy/rules/GDD.mdc`（GDD v0.2）与 `docs/MVP_RULES.md`（规则冻结）
- 规则收口：`docs/GDD_v1.0.md`（Q1–Q10 现状 + 待策划确认表，M4-1）
- 试玩与平衡：`docs/PLAYTEST_v0.2.md`（试玩记录表 + 模拟诊断 + 调整记录，M4-1）
- 体验修复：`docs/UX_FIXES_v0.3.md`（P0/P1 逐条根因与验证 + 战斗可读性/操作反馈/Tween，M4-2a）
- 验收记录：`docs/WEB_ACCEPTANCE.md`
- 基线标签：`v0.2-mvp`；**线上现为 M4-2a 构建**（gh-pages `b969048`，AI r5 + 体验修复，门禁 6,944 断言）

---

## 1. 环境要求

| 项目 | 版本/说明 |
|---|---|
| Godot | **4.7.2.stable**（本机路径 `D:/Godot/Godot_v4.7.2-stable_win64.exe`） |
| 导出模板 | `4.7.2.stable`，须与编辑器版本**完全一致**，且包含 `web_nothreads_release.zip` |
| 渲染器 | `gl_compatibility`（Web 端即 WebGL 2.0） |
| Python | 3.10+（导出脚本；线上验收脚本另需 `numpy` / `scipy` / `Pillow`） |
| Node.js | 18+（仅线上验收脚本 `scripts/web_acceptance.mjs` 需要） |
| Playwright | 经 `@playwright/cli` 提供 Chromium（同上，仅验收脚本需要） |

Godot 路径可用环境变量 `GODOT_BIN` 或 `--godot` 参数覆盖，无需改脚本。

## 2. 本地运行（桌面窗口）

```bash
# 项目根目录执行
D:/Godot/Godot_v4.7.2-stable_win64.exe --path .
```

主场景 `scenes/main.tscn`，1280×720 横屏，stretch `canvas_items` / `expand`。
桌面存档位于 `user://save.json`（Windows 通常在 `%APPDATA%/Godot/app_userdata/Turn-Based Dice Battle/`）。

清空桌面存档（重新开始验收）：

```bash
D:/Godot/Godot_v4.7.2-stable_win64.exe --path . --script res://tests/ui_progress_play.gd -- --reset
```

## 3. 测试

### 3.1 全量 headless 测试（13 个脚本，规则/AI/模拟/存档/UI 布局）

```bash
python scripts/export_web.py            # 内含测试门禁，见 §4
# 或单独跑某一个：
D:/Godot/Godot_v4.7.2-stable_win64.exe --headless --path . --script res://tests/test_battle_rules.gd
```

判定以**退出码**为准（0 = 通过）。各脚本末行输出 `Results: N passed, 0 failed`
（`test_ui_layout.gd` 为 `UI layout results: ...`）。

| 脚本 | 覆盖 |
|---|---|
| `smoke_test.gd` | 工程可加载、基础冒烟 |
| `test_battle_rules.gd` | 骰点倍率、克制、顺位、同点无效等核心规则 |
| `test_attributes.gd` | 属性与双抗减伤公式 |
| `test_data_repository.gd` / `test_data_validation.gd` | JSON 数据加载与校验 |
| `test_battle_service.gd` | 服务层提交/结算/事件流 |
| `test_ai_legal.gd` | AI 方案合法性（A14） |
| `test_simulation.gd` | 1000 场无头模拟与指标（A15） |
| `test_view_model.gd` | 视图模型与中文日志映射 |
| `test_save_service.gd` | 存档、解锁、星级纯逻辑 |
| `test_stage_select.gd` | 选关状态流转 |
| `test_ui_layout.gd` | 1280×720 布局断言 |
| `test_shields.gd` | 护盾/真实护盾 |

当前基线（M4-1 平衡 r2 后）：**13/13 退出码 0，合计 6,152 项断言通过**。
（M3 基线为 4,999；`test_battle_service`/`test_ai_legal` 为数据驱动断言，
敌方数值变化改变对局轨迹从而改变断言次数，0 失败即通过。）

### 3.3 平衡诊断分析（非门禁，M4-1）

```bash
D:/Godot/Godot_v4.7.2-stable_win64.exe --headless --path . --script res://tests/sim_analysis.gd -- --n=1000 --out=build/sim_analysis.json
```

三类模式分开统计（`ai_exhaustive` 最优基准 / `ai_coordinate` 线上参谋实际模式 /
`random_legal` 随机合法下界），覆盖 3 关 + 镜像阵容，输出胜率、平均回合、
30 回合上限触发率与原因分解、技能使用率（提交/生效双口径）、职位战绩。
固定种子 20261223 起可复现；结果与调整记录见 `docs/PLAYTEST_v0.2.md`。

### 3.2 带渲染的 UI 自动操作脚本（非 headless，会弹窗）

```bash
D:/Godot/Godot_v4.7.2-stable_win64.exe --path . --script res://tests/ui_autoplay.gd
D:/Godot/Godot_v4.7.2-stable_win64.exe --path . --script res://tests/ui_progress_play.gd
D:/Godot/Godot_v4.7.2-stable_win64.exe --path . --script res://tests/ui_restart_check.gd
```

它们通过按钮信号自动打关并截图到 `screenshots/`，不修改 `core/` 规则。

## 4. Web 导出

```bash
python scripts/export_web.py
# 自定义 Godot 路径：
python scripts/export_web.py --godot "D:/Godot/Godot_v4.7.2-stable_win64.exe"
```

四个阶段，任一失败即中止（退出码 1）：

1. **测试门禁**：依次跑 §3.1 的 13 个脚本，任一非 0 立即停止，不导出；
2. **导出**：`--headless --export-release "Web" build/web/index.html`；
3. **清单**：打印 `build/web/` 全部文件与字节数；
4. **打包**：`build/web.zip`（zip 根即站点根，`index.html` 在根部）。

导出预设要点（`export_presets.cfg`）：`variant/thread_support=false`（单线程）、
`variant/extensions_support=false`（无 GDExtension）。单线程导出**不需要** COOP/COEP 响应头。

本地预览：

```bash
python -m http.server 8090 --directory build/web
# 浏览器打开 http://localhost:8090/index.html
```

Web 存档走 IndexedDB（库名 `/userfs`，Emscripten FS）。清空线上/本地 Web 存档：
在浏览器 DevTools → Application → IndexedDB 删除 `/userfs`（需先关闭页面释放连接）。

## 5. 部署

### 5.1 托管要求

| 项目 | 要求 |
|---|---|
| 上传内容 | `build/web/` 全部 12 个文件，或解压 `build/web.zip` |
| 入口 | `/index.html`（站点根 `/` 亦可） |
| HTTPS | **必须**（GDD T7；IndexedDB 仅在 https 与 localhost 可用） |
| MIME | `.wasm` 必须 `application/wasm`，否则流式编译失败 |
| COOP/COEP | 不需要（单线程） |
| 其它 | 纯静态；建议开 gzip/brotli 与静态资源缓存 |

### 5.2 当前部署：GitHub Pages

线上地址 <https://achanzi.github.io/dice-battle/>，仓库
[achanzi/dice-battle](https://github.com/achanzi/dice-battle)（**公开**——免费账号 Pages 仅支持公开仓库），
发布分支 `gh-pages`（当前 `b969048`，M4-2a 构建，父 `44862c3` 快进），仅含导出物 + `.nojekyll`，不含源码与凭证；
源码在 `main` 分支（含测试/文档，无凭证，`build/` 已忽略）。

更新流程：重新导出 → 把 `build/web/` 内容更新到 `gh-pages` 分支根目录 → 等 Pages 构建完成。
M4-1 实测可用的免切换工作区做法（临时 index 构建提交后直推）：

```bash
git fetch <url> gh-pages:refs/remotes/tmp-remote/gh-pages
export GIT_INDEX_FILE=$PWD/build/ghpages.index
git read-tree refs/remotes/tmp-remote/gh-pages
for f in build/web/*; do
  git update-index --add --cacheinfo 100644,$(git hash-object -w "$f"),"$(basename "$f")"
done
commit=$(git commit-tree $(git write-tree) -p refs/remotes/tmp-remote/gh-pages -m "deploy: web build")
unset GIT_INDEX_FILE
git push <url> $commit:refs/heads/gh-pages   # 快进推送，无需 force
```

若 `git push` 报 `schannel: server closed abruptly`：加
`-c http.sslBackend=openssl -c http.proxy="$HTTPS_PROXY" -c http.version=HTTP/1.1`
（本项目实测有效，M4-1 源码/标签/部署推送均用此通道）。

```bash
# 方式 A：常规 git（网络通畅时）
git checkout --orphan gh-pages-new
git rm -rf --cached .
cp -r build/web/. .
touch .nojekyll
git add -A && git commit -m "deploy: web build"
git push -f origin gh-pages-new:gh-pages
```

若 `git push` 被本机代理拦截（本项目实测出现 `CONNECT tunnel failed, response 504`），
可改用 **GitHub Git Data API**（blobs → trees → commits → refs）逐文件上传，
本次部署即用此通道完成，详见 `docs/WEB_ACCEPTANCE.md` §4.1。

> 注意：仓库公开是免费账号 Pages 的硬性要求；`github.io` 在国内部分网络下可能不稳定。

## 6. 线上验收（A16）

```bash
node scripts/web_acceptance.mjs --out screenshots/web_online
# 指定其它地址：
node scripts/web_acceptance.mjs https://example.com/game/ --out screenshots/web_online
```

真实 Chromium 无头驱动，覆盖：首屏计时、WebGL 2.0 后端、新存档锁定、
**故意打输验证不解锁**、参谋策略**完整打通 3 关**、赢一关后刷新进度保留、
IndexedDB 存档直读、5 种分辨率布局矩阵、全程 console error / 404 监控。

产出：`screenshots/web_online/NN_*.png` 与 `report.json`。
退出码：`0` 全通过 / `1` 有失败项 / `2` 环境或致命错误。

实现说明：游戏日志只写进 `RichTextLabel`（`view/` 内无 `print`），且右侧操作列会随
详情面板内容高度位移，因此脚本**不使用固定坐标、不依赖 console 日志**，而是每步截图后
用 numpy/scipy 按控件填充色求真实包围盒再点击，并以结果面板按钮数判定胜负。

两点性能/网络注意：

- 结算回放交给游戏自带的「自动播放」按钮推进（`view/BattleView.gd` `_on_play_all`），
  脚本只用轻量探针轮询阶段，不再逐帧点击「下一步」，整轮耗时大幅降低。
- Playwright **不读** `HTTP_PROXY`/`HTTPS_PROXY` 环境变量。脚本会把该变量显式传给
  `chromium.launch({proxy})`；若本机直连 `github.io` 过慢会导致首帧等待超时（退出码 2）。
  设置 `WB_ACC_NO_PROXY=1` 可强制直连。

## 7. 目录结构

```
core/          纯逻辑（不继承 Node、不访问场景树）：battle / ai / data / util
data/          全部数值与开关（JSON）：heroes/enemies/skills/stages/balance/rules_config/ai_config
view/          Control 层：GameRoot / StageSelectView / BattleView / BattleViewModel 等
scenes/        main.tscn（唯一主场景）
ui/            theme.tres（内置思源黑体，保证中文显示）
tests/         headless 测试 + 带渲染 UI 自动操作脚本
scripts/       export_web.py（导出门禁）/ web_acceptance.mjs（线上验收）
docs/          GDD / 规则冻结 / GDD_v1.0 收口 / 试玩平衡记录 / 内容清单 / Web 验收记录
build/web/     Web 导出产物（git 忽略）
```

## 8. 开发约束

- `core/` 保持纯逻辑：不继承 `Node`、不访问场景树，便于 headless 测试。
- 数值与开关一律走 `data/*.json`，不在代码里硬编码。
- 随机数支持固定种子，保证可复现。
- **不擅自改动 GDD 默认值**；GDD 未规定的缺口以「临时默认 + 配置项 + TODO」处理。
- 修改玩法/规则后须重跑 §3.1 全量测试，再导出、再部署、再验收；**不得只改线上产物**。

## 9. 已知限制

- 浏览器覆盖：仅 Chromium 内核实测；Firefox / Safari / Edge / 移动端**未测**。
- 包体偏大：wasm 37.68 MB + pck 7.93 MB（zip 后 17.60 MB），含 8.3 MB 中文字体。
  GDD Q10 的包体/首屏/内存硬指标尚未提供，暂不做达标判定与优化。
- 竖屏手机未适配（GDD 规定横屏横版，MVP 范围外）。
