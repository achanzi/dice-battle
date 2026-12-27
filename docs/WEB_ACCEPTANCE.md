# Web 发布候选版验收记录（M3 / A16）

> 验收日期：2026-12-23（本地）；2026-12-25 线上部署与首轮实测；2026-12-26 完整自动化线上验收（本地时间 UTC+8）；2026-12-26 M4-1 平衡 r2 重导出重部署后复验（§5.3）；**2026-12-27 M4-2a 体验修复重导出重部署后复验（§5.4）**
> 验收人：AI 开发团队（本地 + 线上实测，全部证据可复核）
> 结论：**A16 本地与线上（GitHub Pages HTTPS）验收均通过**；r0 构建 34/34（§5.2）、r2 构建复验 34/34（§5.3）、**M4-2a 构建复验 39/39，exit=0**（§5.4）
> 线上地址：**<https://achanzi.github.io/dice-battle/>**（公开仓库 [achanzi/dice-battle](https://github.com/achanzi/dice-battle)，`gh-pages` 分支，当前 commit `b969048`，M4-2a 构建）

---

## 1. 构建信息

| 项目 | 内容 |
|---|---|
| 构建基线 commit | r0：`b2c5ad6`（M2 baseline）；r2：`f128705`（M4-1 平衡 r2，2026-12-26）；**M4-2a（当前线上）：`d73229d` + M4-2a 工作区（2026-12-27，gh-pages `b969048`）** |
| 构建 commit | r0：`e71f50a`；r2：`f128705` 工作区导出（`python scripts/export_web.py` exit=0，门禁 13/13、6,152 断言） |
| 部署 commit | r0：`13800bb` → gh-pages `58f4a1b`；**r2：gh-pages `44862c3435f4878fcb52a121264d1d777f784eed`（父 58f4a1b，git push openssl 后端+代理，快进推送）** |
| Godot 版本 | 4.7.2.stable.official.ed1daf0bf（`D:/Godot/Godot_v4.7.2-stable_win64.exe`） |
| 导出模板 | `D:/Godot/editor_data/export_templates/4.7.2.stable/`，`version.txt` = `4.7.2.stable`，与编辑器版本完全一致；含 `web_nothreads_release.zip` |
| 导出预设 | `[preset.0] name="Web"`，`variant/thread_support=false`（单线程）、`variant/extensions_support=false`，`export_path="build/web/index.html"` |
| 渲染器 | `gl_compatibility`（Web 导出恒为 Compatibility/WebGL 2.0，与 GDD T7 一致） |
| 分辨率/方向 | 1280×720 横屏（`window/handheld/orientation=0` = landscape），stretch `canvas_items`/`expand` |
| 导出命令 | `python scripts/export_web.py`（内部：13 个 headless 测试门禁 → `--headless --export-release "Web" build/web/index.html` → 清单 → zip） |
| 导出退出码 | 脚本整体 exit=0；导出阶段 exit=0 |
| 线上地址 | **https://achanzi.github.io/dice-battle/**（2026-12-25 部署，GitHub Pages，强制 HTTPS；见 §4.1） |

## 2. 导出文件清单与大小（build/web/，共 12 个文件）

| 文件 | 大小 |
|---|---:|
| index.html（入口） | 5,453 B |
| index.js | 279,815 B (0.27 MB) |
| index.wasm | 39,514,754 B (37.68 MB) |
| index.pck | 8,312,468 B (7.93 MB) |
| index.png | 21,443 B |
| index.icon.png | 2,294 B |
| index.apple-touch-icon.png | 7,086 B |
| index.audio.worklet.js | 7,298 B |
| index.audio.position.worklet.js | 2,973 B |
| index.png.import / index.icon.png.import / index.apple-touch-icon.png.import | 929 / 944 / 979 B |
| **合计** | **48,156,436 B (45.93 MB)** |
| **build/web.zip（部署包，zip 根即站点根）** | **18,457,150 B (17.60 MB)** |

注：Q10 的包体/加载硬指标尚未由总导演提供，本表仅记录实测值，不做达标判定。

## 3. 实测首屏加载时间（本地 HTTP，非线上）

环境：`python -m http.server 8090 --directory build/web`（localhost，无网络延迟）；IDE 内置浏览器 Chromium 142（Electron 39.8.8，Windows 10 x64）。
口径：从导航开始（navigationStart）到 canvas 首次出现非黑像素（WebGL `readPixels` 轮询，25ms 间隔）。

| 次序 | 条件 | 首屏可交互画面 |
|---|---|---:|
| 第 1 次 | 冷加载（无缓存，wasm 39.5MB + pck 8.3MB 全量下载） | **5,705 ms** |
| 第 2 次 | 刷新（js/png 304 缓存命中，wasm/pck 200 重新传输） | 6,716 ms |
| 第 3 次 | 刷新（同上） | 6,437 ms |
| 第 4 次 | 打完一关后刷新 | 6,130 ms |

- HTML `load` 事件本身 ~112–190 ms（引擎 shell 极小）；耗时主体是 wasm 编译 + 引擎启动 + 8.3MB pck 加载。
- 四次实测范围 **5.7–6.7 秒**（本地回环）。
- wasm/pck 在刷新时未命中 HTTP 缓存（python http.server 不支持范围/强缓存策略）。
- **线上实测（2026-12-25，GitHub Pages）**：首屏可交互画面 **10,258 ms**（冷加载，经本机代理访问）；`load` 事件 1,137 ms；index.js 传输 69,442 B（gzip 生效，原 279,815 B）、index.wasm 传输 10,248,949 B（gzip，原 39.5MB，2,126ms）、index.pck 传输 8,237,916 B（2,929ms）。线上耗时含真实网络传输，与本地口径不可直接对比。
- **线上最终实测（2026-12-26，Playwright 无头 Chromium，走本机代理）**：`waitFirstFrame` **5,442 ms**（canvas 首次出现非黑像素），导航到首帧 **6,928 ms**。口径同上，含真实网络传输与 wasm 编译。

> 网络说明：本机直连 `github.io` 实测仅约 **58 KB/s**（200s 仅下载 11.7 MB / 39.5 MB），走本机 HTTP 代理可达 **4.6 MB/s**（39.5 MB / 8.55s）。Playwright 不读 `HTTP_PROXY`/`HTTPS_PROXY` 环境变量，`scripts/web_acceptance.mjs` 已显式传入 `chromium.launch({proxy})`；未走代理时会因下载过慢触发首帧等待超时（退出码 2）。这是本机网络条件限制，不是游戏或部署产物缺陷（同一 `build/web/` 在本地 `http://localhost:8091` 4.4s 正常启动）。

## 4. 部署状态与上传要求（交付④）

### 4.1 已部署：GitHub Pages（2026-12-25）

| 项目 | 内容 |
|---|---|
| 线上地址 | **https://achanzi.github.io/dice-battle/**（入口 `/index.html`，根路径亦可） |
| 托管 | GitHub Pages（账号 achanzi，经用户确认后使用本机已存 git 凭证） |
| 仓库 | https://github.com/achanzi/dice-battle （**公开**——免费账号 Pages 仅支持公开仓库；仅含 12 个游戏导出物 + `.nojekyll`，不含源码/凭证） |
| 发布分支 | `gh-pages`，commit `58f4a1b00757b8dd259f1a00972a28c64d3a6f8a`（经 GitHub Git Data API 上传；git push 通道被本机代理 504 拦截，API 通道正常） |
| HTTPS | 强制（`https_enforced: true`） |
| wasm MIME | 实测响应头 `Content-Type: application/wasm`（流式编译可用） |
| COOP/COEP | 无需（单线程导出） |
| 更新方式 | 重新导出后，将 `build/web/` 内容更新到 `gh-pages` 分支即可（可复用本次 API 上传方式） |

### 4.2 通用上传要求（迁移到其它托管时适用）

| 项目 | 要求 |
|---|---|
| 上传目录 | `build/web/` 的**全部内容**（12 个文件；或直接解压 `build/web.zip`，zip 根即站点根） |
| 入口路径 | `/index.html`（站点根路径 `/` 亦可，需托管默认文档指向 index.html） |
| HTTPS | **必须 HTTPS**（GDD T7：正式发布需安全上下文；IndexedDB 在 https 与 localhost 下可用） |
| MIME | `.wasm` 必须以 `application/wasm` 返回（否则 wasm 流式编译失败）；`.pck` 建议 `application/octet-stream`；`.js` 为 `application/javascript` |
| COOP/COEP | **不需要**（单线程导出，`thread_support=false`，无 SharedArrayBuffer 依赖；实测 `crossOriginIsolated=false` 正常运行） |
| 其它 | 纯静态即可，无需服务端逻辑；建议开启 gzip/brotli 与静态资源缓存 |

本地复验命令（任何人可重跑）：

```bash
python scripts/export_web.py          # 测试门禁 + 导出 + 清单 + zip
python -m http.server 8090 --directory build/web
# 浏览器打开 http://localhost:8090/index.html
```

## 5. A16 逐条验收结果

验收环境：本地 `http://localhost:8090/index.html`（2026-12-23）+ 线上 `https://achanzi.github.io/dice-battle/`（2026-12-25）；IDE 内置浏览器 Chromium 142（UA：`...Chrome/142.0.7444.265 Electron/39.8.8...`），Windows 10 x64。

### 5.0 线上补充实测（2026-12-25，同一构建产物）

| 子项 | 线上结果 | 证据 |
|---|---|---|
| HTTPS 打开即玩 | **通过** | `https://achanzi.github.io/dice-battle/` 加载后直接进入选关并开始游玩 |
| 无 404 / 加载失败 | **通过** | 5 个请求全 200（index.html/js/png/wasm/pck），`failedOnly` 0 条 |
| 控制台无 error | **通过** | error 0 条、warn 0 条；引擎日志确认 WebGL 2.0 Compatibility、single-threaded |
| 完整打完一关 | **通过** | 真实点击打完第一章 **13 回合**（与本地同一参谋策略、同一结果），胜利面板「胜利！(第一章·哨站遭遇) 本次★★☆ 最佳★★☆」（截图 08）；日志含 CLASH/CRIT/RETARGET/SHIELD/HEAL/MISS/KILL/BATTLE_END |
| 刷新后进度保留 | **通过** | 整页刷新后：进度 **1/3**、第 1 章「已通关 最佳★★☆（可重打刷新）」、第 2 章「可挑战」、第 3 章「未解锁」（截图 09） |
| IndexedDB（HTTPS 安全上下文） | **通过** | `indexedDB.databases()` 返回 `[{"name":"/userfs","version":21}]`，胜利后刷新读回生效 |
| 横屏布局 | **通过** | 线上另经 720×667、960×719 视口验证，布局正常无裁切（截图 07–09） |

### 5.2 最终自动化线上全量验收（2026-12-26，34/34 通过，exit=0）

命令（项目根目录，需设置 `HTTPS_PROXY`；Python 仅用于本脚本之外的导出）：

```bash
node scripts/web_acceptance.mjs --out screenshots/web_online
# 实际输出：checks: 34/34 passed, exit=0；报告 screenshots/web_online/report.json
```

环境：Playwright 无头 Chromium（Chrome/142），1280×720 起步，线上 HTTPS 地址，全新存档（无 IndexedDB 数据）。
判定方式：**不使用固定坐标、不依赖 console 日志**（`view/` 无 `print`，日志只写 `RichTextLabel`；`BattleView.gd:203` 的 `fit_content` 使详情面板撑高、操作列与骰子池上下位移）。脚本在页面内用 `gl.readPixels` + 连通域/行带切分定位控件，只回传 JSON；回放交给游戏自带「自动播放」推进，速度通过选关界面既有下拉框设为「快速」（`settings.replaySpeed=fast`，存档仍为全新 0/3）。

| # | A16 / 交付项 | 实测结果 | 证据 |
|---|---|---|---|
| 1 | WebGL 2.0 / Compatibility 渲染后端 | **通过** | 引擎日志 `OpenGL API OpenGL ES 3.0 (WebGL 2.0 (OpenGL ES 3.0 Chromium)) - Compatibility`；`canvas.getContext('webgl2')` 成功 |
| 2 | 新存档第 2/3 关锁定 | **通过** | 3 关卡卡文字亮像素 `ink=977,0,0`（锁定卡 `modulate=0.55` 压暗文字） |
| 3 | 新存档点击第 2/3 关无法进入 | **通过** | 真实鼠标点击后仍停留选关（`01`、`02`） |
| 4 | 故意打输第 1 关（30 回合上限按存活/Hp 判负） | **通过** | 失败面板「失败… 失败/平局不解锁进度，可重试」，2 按钮（`04`） |
| 5 | **失败不解锁下一关** | **通过** | 失败后第 2 关 `ink2=0` 仍锁定，点击无法进入（`05`） |
| 6 | 失败后可重试第 1 关 | **通过** | 重新进入第 1 关成功 |
| 7 | 参谋策略完整打通第 1 关 | **通过** | **13 回合**胜利，本次★★☆ 最佳★★☆，3 按钮（`06`） |
| 8 | 第 1 关胜利后 IndexedDB 落盘 | **通过** | 1,184 ms 后读回 `{"clearedStages":{"stage_01":2},"unlockedStage":"stage_02",...}` |
| 9 | **赢一关后刷新页面进度保留** | **通过** | 刷新后 `ink1=1752`（已通关）、`ink2=919`（第 2 关解锁）、`ink3=0`（第 3 关仍锁定）（`07`） |
| 10 | 参谋策略打通第 2 关 | **通过** | **9 回合**胜利，本次★★★（`08`） |
| 11 | 赢第 2 关后第 3 关解锁 | **通过** | `ink3=943`，点击可进入（`09`） |
| 12 | 参谋策略打通第 3 关（末关） | **通过** | **15 回合**胜利，本次★★★，2 按钮面板（`10`） |
| 13 | 第 3 关胜利后 IndexedDB 落盘 | **通过** | 70 ms 后读回 `{"clearedStages":{"stage_01":2,"stage_02":3,"stage_03":3},...}` |
| 14 | 全通横幅 + 最终刷新 3/3 | **通过** | 「🎉 全部通关！总星级 ★☆☆ 8/9」；刷新后三关均「已通关」（`11`、`12`） |
| 15 | IndexedDB `/userfs` 存在且存档含三关 | **通过** | `indexedDB.databases()` → `[{"name":"/userfs","version":21}]`；`FILE_DATA` 最新 timestamp 记录含三关 ID |
| 16 | 控制台无 error / 无未捕获异常 / 无失败请求或 404 | **通过** | `consoleErrors=[]`、`pageErrors=[]`、`failedRequests=[]` |

横屏分辨率矩阵（每档均截选关 + 战斗两图，并验证可进入战斗、3 关卡卡 / 6 骰子 / 12 英雄卡 / 6 操作按钮齐全）：

| 视口 | 选关卡 | 战斗骰子 | 英雄卡 | 操作按钮 | 可进入战斗 | 结果 | 截图 |
|---|---:|---:|---:|---:|---|---|---|
| 1920×1080 | 3 | 6 | 12 | 6 | 是 | **通过** | `13`、`14` |
| 1366×768 | 3 | 6 | 12 | 6 | 是 | **通过** | `15`、`16` |
| 1280×720 | 3 | 6 | 12 | 6 | 是 | **通过** | `17`、`18` |
| 1024×600 | 3 | 6 | 12 | 6 | 是 | **通过** | `19`、`20` |
| 960×540 | 3 | 6 | 12 | 6 | 是 | **通过** | `21`、`22` |

### 5.3 M4-1 平衡 r2 重部署后线上复验（2026-12-26，34/34 通过，exit=0）

背景：M4-1 调整 `data/balance.json`（r2：stage_01 1.10/1.05、stage_02 1.30/1.20、stage_03 1.25/1.20，详见 `docs/PLAYTEST_v0.2.md` §5）。按纪律走完整链路：**重跑门禁 → 重导出 → 重部署 → 线上复验**，未只改线上产物。

实际命令与结果：

```bash
python scripts/export_web.py                    # exit=0；门禁 13/13、6,152 断言；12 文件 47.56MB，zip 19.11MB
# gh-pages 更新（临时 index 构建提交，不动工作区/main）：
git push https://github.com/achanzi/dice-battle.git 44862c3:refs/heads/gh-pages
#   → 58f4a1b..44862c3（快进），exit=0
node scripts/web_acceptance.mjs --out screenshots/web_online
#   → checks: 34/34 passed, exit=0（09:32:01→09:39:41 UTC，7m40s）
```

线上产物核验：`index.html` 5,454 B、`index.pck` 10,028,160 B（application/octet-stream）、`index.wasm` 39,514,754 B（application/wasm），与新导出清单逐字节一致；`main` 分支与 `v0.2-mvp` 标签未受影响。

r2 复验关键结果（与 r0 §5.2 对照）：

| 项 | r0（2026-12-26 上午） | **r2（本次）** |
|---|---|---|
| 34 项检查 | 34/34 exit=0 | **34/34 exit=0** |
| 必败局 | 30 回合判负、不解锁、可重试 | 同（30 回合，行为不变） |
| 参谋通关回合 | 13 / 9 / 15 | **15 / 15 / 18**（难度上调生效） |
| 星级 | ★2 / ★3 / ★3（8/9） | **★2 / ★2 / ★1（5/9）**（存档 `{"stage_01":2,"stage_02":2,"stage_03":1}`；第3关 18 回合>15 失快速星且 1★ 说明有减员；第2关 15 回合压线，2★ 的具体组合存档不区分，未核实） |
| 刷新进度保留 / IndexedDB | 通过 | 通过（落盘 1,611ms / 101ms，窗口略变，已知限制⑤仍适用） |
| console error / 404 | 0 | 0 |
| 首帧 | 5,442ms | 14,300ms（本次网络波动，非构建回归；wasm 字节数与 r0 完全一致） |
| 5 档分辨率矩阵 | 全通过 | 全通过（截图 13–22 已覆盖为 r2 构建） |

星级从 8/9 降到 5/9 正是 r2 的设计意图（星级区分度提高，见 PLAYTEST §5.2 结论 5）；「失败/平局不解锁」「胜利才记进度」等规则行为零变化。

### 5.4 M4-2a 体验修复重部署后线上复验（2026-12-27，39/39 通过，exit=0）

背景：M4-2a 处理 PLAYTEST §6.1 P0/P1（AI 释放条件阈值门槛 r5、skill_mage cost 4→3、V4 胜利落盘确认）并新增战斗可读性/操作反馈/Tween（详见 `docs/UX_FIXES_v0.3.md`）。规则冻结值零改动。按纪律走完整链路：**重跑门禁 → 重导出 → 重部署 → 线上复验**。

实际命令与结果：

```bash
python scripts/export_web.py                    # exit=0；门禁 13/13、6,944 断言；12 文件 49.79MB，zip 21.01MB
# 部署：git push 被本机代理 504 拦截 → GitHub Git Data API（blobs→trees→commits→refs PATCH）
#   仅 index.html/index.pck 变化；commit b969048（父 44862c3 快进，force=false）
node scripts/web_acceptance.mjs https://achanzi.github.io/dice-battle/ --out screenshots/web_online_m42a
#   → checks: 39/39 passed, exit=0（15:57:38→16:13:08 UTC，15m30s）
```

线上产物核验：`index.html` 5,454 B、`index.pck` **12,367,356 B**（application/octet-stream）、`index.wasm` 39,514,754 B（application/wasm，与 r2 逐字节相同）；`main` 与 `v0.2-mvp` 标签未动。

关键结果（与 r2 §5.3 对照）：

| 项 | r2 | **M4-2a（本次）** |
|---|---|---|
| 检查项 | 34/34 | **39/39**（新增：确认层弹出/遮罩拦鼠标/取消回准备/**V4 瞬刷不丢进度**/瞬刷后解锁） |
| 必败局 | 30 回合判负 | 同（行为不变） |
| 参谋通关回合 | 15/15/18 | **9/20/26**（AI r5：击杀线强化+回复门槛；第 3 关 26<30 不再拖满） |
| 星级 | ★2/★2/★1（5/9） | **★2/★1/★1（4/9）**（第 2 关 20 回合>15 失快速星；副作用登记 UX_FIXES §8.4） |
| V4 瞬刷 | 未测（脚本轮询绕开） | **PASS**（面板出现即 reload，进度保留；已知限制⑤的窗口已消除） |
| console error / 404 | 0 | 0 |
| 首帧 | 14,300ms | 10,729ms（pck +2.34MB 无加载回归；波动范围内） |
| 5 档分辨率矩阵 | 全通过 | 全通过 |

验收脚本判据同步修复 4 处（英雄卡片投影法/操作列搜索下界/回放推进开关误用/结果面板 comps tol 语义），详见 `docs/UX_FIXES_v0.3.md` §6；游戏源码与判据修复相互独立。截图证据 `screenshots/web_online_m42a/`（01–24 + report.json）。

### 5.1 本地实测明细（2026-12-23）

| A16 子项 | 结果 | 证据 |
|---|---|---|
| 经静态托管访问 index.html，浏览器打开即玩（无需安装） | **通过** | 5 个请求全部 200/304；页面加载后直接进入选关界面并开始游玩 |
| 无 404 / 资源加载失败 | **通过** | BrowserNetwork `failedOnly` 过滤 0 条（全程多次核查）；请求清单：index.html 200、index.png 304、index.js 304、index.wasm 200（679ms）、index.pck 200（412ms） |
| 控制台无 error | **通过** | 引擎启动日志仅 3 条 log（版本、WebGL2、构建配置）；error 级过滤 0 条；warn 0 条。构建配置自述：`Emscripten 4.0.20, single-threaded, no GDExtension support` |
| 完整打完一关 | **通过** | 从**全新存档**（先删除 IndexedDB `/userfs` 库）开始，真实鼠标点击 + 键盘操作打完第一章 13 回合：参谋自动分配→锁定回合→自动播放，循环 13 次；胜利面板「胜利！(第一章·哨站遭遇) 本次★★☆ 最佳★★☆」（截图 05）。战斗日志含 CLASH/SHIELD/HEAL/KILL/ENERGY/SKIP_DEAD/BATTLE_END，规则表现与 GDD 一致 |
| 刷新后进度保留 | **通过** | 胜利后整页刷新（F5 等效 reload）：通关进度 **1/3**、第 1 章「已通关 最佳★★☆（可重打刷新）」、第 2 章「可挑战」、第 3 章「未解锁」（截图 06） |
| 横屏布局正常 | **通过（有备注）** | 1280×720 横屏设计；在 690×719 与 726×673 两种非 16:9 视口下 `expand` 拉伸布局均正常、无控件裁切（截图 01–06）。**未在恰好 1280×720 的独立浏览器窗口实测**（内置浏览器面板尺寸受限）；桌面端 1280×720 布局已由既有 `test_ui_layout.gd`（51 断言）覆盖 |
| WebGL 2.0 下无报错 | **通过** | 引擎日志：`OpenGL API OpenGL ES 3.0 (WebGL 2.0 (OpenGL ES 3.0 Chromium)) - Compatibility`；`canvas.getContext('webgl2')` 实测成功；全程 0 error |
| IndexedDB 存档可读写 | **通过** | `indexedDB.databases()` 返回 `[{"name":"/userfs","version":21}]`；直接读取 `FILE_DATA` object store，可见存档 JSON 字节流 `{"clearedStages":{"stage_01":2},"settings":...`，写入时间戳 `2026-12-23T14:57:55Z` 与胜利时刻吻合；刷新后读回生效 |

### 已测浏览器与分辨率

| 浏览器/环境 | 版本 | 视口 | 状态 |
|---|---|---|---|
| Playwright 无头 Chromium（线上 HTTPS 全量验收） | Chrome/142，Windows 10 x64 | **1920×1080、1366×768、1280×720、1024×600、960×540** | **已测**（3 关完整通关 + 失败不解锁 + 刷新存档 + 5 档矩阵，§5.2） |
| IDE 内置浏览器（Chromium/Electron） | Chrome 142.0.7444.265 / Electron 39.8.8，Windows 10 x64 | 690×719、456×673、726×673（DPR 2） | **已测**（完整通关+刷新存档） |
| Chrome（独立安装版，有头 GUI） | — | — | **未测**（仅 Chromium 142 内核无头/内置浏览器实测） |
| Edge | — | — | **未测** |
| Firefox | — | — | **未测** |
| Safari（macOS/iOS） | — | — | **未测** |
| Android 浏览器/微信内置 | — | — | **未测** |
| 1280×720 精确视口 | — | 1280×720 | **已测**（Web 端 §5.2 矩阵；桌面端另有 headless 布局测试 51 断言） |

## 6. 截图证据（screenshots/web_acceptance/）

| 文件 | 内容 |
|---|---|
| `01_stage_select_fresh.jpg` | 全新存档选关：进度 0/3，第 1 章可挑战、2/3 章锁定 |
| `02_battle_prepare_r1.jpg` | 第 1 回合准备阶段（12 英雄双列站位、骰子池、右侧操作栏） |
| `03_battle_prepare_r9.jpg` | 第 9 回合准备阶段（中盘，双方已有阵亡） |
| `04_battle_prepare_r12.jpg` | 第 12 回合准备阶段（敌方仅剩守护 1 人） |
| `05_victory_panel.jpg` | 第 13 回合胜利面板：本次★★☆ 最佳★★☆；日志含 KILL/BATTLE_END |
| `06_after_reload_progress.jpg` | 刷新后选关：进度 1/3、第 1 章已通关最佳★★☆、第 2 章可挑战、第 3 章未解锁 |
| `07_online_stage_select.jpg` | **线上**（2026-12-25）选关初始界面（HTTPS） |
| `08_online_victory.jpg` | **线上**第 13 回合胜利面板：本次★★☆ 最佳★★☆；日志含 KILL/BATTLE_END |
| `09_online_after_reload.jpg` | **线上**刷新后选关：进度 1/3、第 1 章已通关最佳★★☆、第 2 章可挑战、第 3 章未解锁 |

### 最终自动化验收截图（screenshots/web_online/，§5.2）

| 文件 | 内容 |
|---|---|
| `01_fresh_select.png` / `02_fresh_locked_click.png` | 全新存档选关（2/3 关锁定灰显）及点击锁定关无效 |
| `03_stage1_prepare.png` | 第 1 关准备阶段（12 英雄、骰子池、操作列） |
| `04_stage1_defeat_panel.png` | 故意打输 30 回合后的失败面板（2 按钮：「再战本关」「返回选关」） |
| `05_select_after_defeat.png` | 失败后选关：第 2 关仍未解锁 |
| `06_stage1_victory.png` | 第 1 关 13 回合胜利（本次★★☆，3 按钮） |
| `07_after_win1_reload.png` | 赢第 1 关后刷新：1/3 已通关、第 2 关解锁、第 3 关锁定 |
| `08_stage2_victory.png` / `09_select_after_stage2.png` | 第 2 关 9 回合胜利（★★★）及第 3 关解锁 |
| `10_stage3_victory.png` / `11_all_clear_select.png` | 第 3 关 15 回合胜利（★★★）及全通横幅「总星级 8/9」 |
| `12_final_reload_3of3.png` | 最终刷新：三关均「已通关」，进度 3/3 |
| `13`–`22` | 1920×1080 / 1366×768 / 1280×720 / 1024×600 / 960×540 五档选关+战斗布局 |
| `report.json` | 34 项检查明细、计时、分辨率矩阵、存档内容与错误列表 |

## 7. 全量测试门禁结果（导出前，13 个脚本全部 exit=0）

| 测试脚本 | 退出码 | 断言 |
|---|---:|---|
| smoke_test.gd | 0 | 24 passed, 0 failed |
| test_battle_rules.gd | 0 | 45 passed, 0 failed |
| test_attributes.gd | 0 | 32 passed, 0 failed |
| test_data_repository.gd | 0 | 16 passed, 0 failed |
| test_data_validation.gd | 0 | 29 passed, 0 failed |
| test_battle_service.gd | 0 | 125 passed, 0 failed |
| test_ai_legal.gd | 0 | 3956 passed, 0 failed |
| test_simulation.gd | 0 | 19 passed, 0 failed（含 1000 场随机模拟，A15） |
| test_view_model.gd | 0 | 610 passed, 0 failed |
| test_save_service.gd | 0 | 32 passed, 0 failed |
| test_stage_select.gd | 0 | 19 passed, 0 failed |
| test_ui_layout.gd | 0 | 51 passed, 0 failed |
| test_shields.gd | 0 | 41 passed, 0 failed |
| **合计** | 全 0 | **4,999 项断言通过，0 失败** |

（导出后复跑结果见 §9。）

## 8. 已知问题与限制

1. ~~线上未部署~~ **已解决（2026-12-25）**：已部署 GitHub Pages 并完成线上 A16 全量实测（§4.1、§5.2，34/34 exit=0）。注意：免费账号 Pages 要求仓库公开；国内部分网络访问 `github.io` 可能不稳定（本次经本机代理实测正常）。
2. **浏览器覆盖有限**：仅 Chromium 142 内核实测；Firefox/Safari/Edge/独立安装版 Chrome/移动端**未测**（§5 表）。
3. **包体较大**：wasm 37.68MB + pck 7.93MB（zip 后 17.60MB）。pck 中含 8.3MB 中文字体（NotoSansSC）与历史验收截图（`screenshots/*.png` 被 `all_resources` 过滤器打包）。Q10 硬指标未定，暂不优化；后续可考虑字体子集化与导出排除截图目录（需总导演确认后另行任务）。**M4-2a 更新**：新增测试/验收截图使 pck 涨到 11.79MB（总 49.79MB / zip 21.01MB），wasm 不变；排除截图目录的收益随之增大，仍待确认。
4. **刷新时 wasm/pck 未命中缓存**：本地 python http.server 的缓存策略所致；线上托管建议配置强缓存（未验证效果）。
5. ~~IDBFS 落盘有极短异步窗口~~ **已修复（2026-12-27，M4-2a）**：Godot Web 的 `user://` 经 Emscripten IDBFS `autoPersist` 异步同步到 IndexedDB（实测窗口 70–1,184 ms）。M4-2a 起胜利面板出现前经 `SaveService.flush_persist` 驱动 `FS.syncfs(false, cb)` 确认落盘，确认前结果按钮禁用并显示「正在保存进度…」（超时 3s 兜底不卡死）；线上「面板出现即强刷」检查 PASS（§5.4）。历史风险描述保留供追溯：若玩家在胜利瞬间（<1s）立刻强刷，旧构建理论上存在进度未落盘风险。
6. **竖屏手机**：GDD 规定横屏横版，未做竖屏适配与提示（MVP 范围外，未测）。
7. **本机直连 `github.io` 带宽受限（~58 KB/s）**：须走代理才能在合理时间内完成 39.5 MB wasm 下载；验收脚本已显式使用 `HTTPS_PROXY`，详见 §3 网络说明。非游戏缺陷。

## 9. 导出后全量回归（交付⑥）

复跑时间：2026-12-23 23:0x（本地，导出与浏览器验收完成后）。命令模板：
`D:/Godot/Godot_v4.7.2-stable_win64.exe --headless --path . --script res://tests/<name>.gd`（cwd=项目根）。

| 测试脚本 | 真实退出码 | 结果行（原文） |
|---|---:|---|
| smoke_test.gd | **0** | Results: 24 passed, 0 failed |
| test_battle_rules.gd | **0** | Results: 45 passed, 0 failed |
| test_attributes.gd | **0** | Results: 32 passed, 0 failed |
| test_data_repository.gd | **0** | Results: 16 passed, 0 failed |
| test_data_validation.gd | **0** | Results: 29 passed, 0 failed |
| test_battle_service.gd | **0** | Results: 125 passed, 0 failed |
| test_ai_legal.gd | **0** | Results: 3956 passed, 0 failed |
| test_simulation.gd | **0** | Results: 19 passed, 0 failed |
| test_view_model.gd | **0** | Results: 610 passed, 0 failed |
| test_save_service.gd | **0** | Results: 32 passed, 0 failed |
| test_stage_select.gd | **0** | Results: 19 passed, 0 failed |
| test_ui_layout.gd | **0** | UI layout results: 51 passed, 0 failed |
| test_shields.gd | **0** | Results: 41 passed, 0 failed |

**13/13 脚本退出码 0，合计 4,999 项断言通过，0 失败。** 与导出前门禁结果完全一致，导出与浏览器验收未引入回归。

2026-12-26 线上最终验收（§5.2）完成后再次复跑同一组 13 个脚本，结果逐项一致：**13/13 退出码 0，4,999 项断言通过，0 失败**（`TOTAL=13 FAIL=0`）。游戏源码自 `e71f50a` 构建以来零改动，线上验收仅修正验收脚本，无需重导出/重部署。

**M4-2a（2026-12-27）**：源码改动后重跑门禁 **13/13 exit=0，6,944 项断言通过，0 失败**（`build/export_m42a_r5.log`；较 r2 的 6,152 净增 792，逐脚本：test_ai_legal 5,107→5,730（+623，阈值门槛整局合法性）、test_view_model 610→698（+88）、test_save_service 32→41（+9）、test_ui_layout 51→123（+72），其余 9 脚本逐项不变）。窗口 UI 回归另测：ui_autoplay 23/0、ui_restart 0 failed、test_ui_layout 123/0、ui_progress_play 28/0（`--reset` 清档后），全部 exit=0。线上复验 39/39（§5.4）。

## 10. 交付自检结论

- 本地权威材料：GDD v0.2 全文（含 T7/A16/Q10）、`export_presets.cfg`、`project.godot`、模板目录 `version.txt` 均已逐项核对；Godot 导出行为参照 `godot-export` skill（其引用 Godot 官方导出文档）。
- 实测核对项：预设单线程/渲染器/横屏、模板版本匹配、导出退出码、12 文件清单与字节数、zip 大小、4 次本地首屏计时 + 2 次线上首屏计时、网络 0 失败、控制台 0 error、完整通关 3 关（13/9/15 回合）、失败不解锁、刷新进度保留、IndexedDB 库与存档内容直读、5 档分辨率矩阵、导出前后两轮全量测试真实退出码。
- 发现并修正：导出脚本汇总正则漏配 `test_ui_layout` 的 `UI layout results:` 输出（已改为大小写不敏感匹配，门禁判定本就以退出码为准，不影响本次结论）。
- 线上验收工具修正（**游戏源码零改动**，故无需重导出/重部署）：Playwright 不读代理环境变量 → 显式传入 `proxy`；详情面板 `fit_content` 使控件位移 → 改为每次实时像素定位；小分辨率下 3×3 闭运算粘连按钮 → 改用行/列暗像素带切分；IDBFS 保留 `.bak` 旧档 → 直读时按 `timestamp` 取最新记录；回放逐帧点击过慢 → 改用游戏自带「自动播放」+ 页面内 `readPixels` 连通域分析。
- 未核实项（已在文中明确标注）：在线加载/包体/内存硬指标（GDD Q10 待提供）、Chromium 以外浏览器、移动端、竖屏。
