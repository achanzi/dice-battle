#!/usr/bin/env node
/**
 * M3 线上 A16 验收驱动（Playwright 真实 Chromium，无头）。
 * 用法：node scripts/web_acceptance.mjs [URL] [--out <目录>]
 * 默认 URL https://achanzi.github.io/dice-battle/，输出 screenshots/web_online/。
 *
 * 定位策略（v3）：不使用固定坐标、不依赖 console 日志。
 *  - 游戏日志只写进 RichTextLabel（view/ 无 print），console 抓不到状态；
 *  - 右侧操作列高度由详情面板 fit_content 撑开，会随内容位移；
 *  因此每次操作前截图 → numpy 按控件填充色求出真实包围盒 → 点击其中心，
 *  并用顶部提示文案区域的像素变化 + 结果面板出现来判定状态。
 *
 * 流程：
 *  1. 首屏计时 + 引擎 banner（addInitScript 提前钩 console）+ 新存档第2/3关锁定
 *  2. 故意打输第1关（低骰给高攻、全部指向敌方守护重锤）→ 失败面板 → 第2关仍锁定
 *  3. 参谋策略打通第1关 → 刷新 → 进度保留 + 第2关解锁
 *  4. 打通第2关 → 第3关 → 全通横幅 → 最终刷新读 IndexedDB 存档
 *  5. 分辨率矩阵（1920×1080/1366×768/1280×720/1024×600/960×540）选关+战斗
 *  6. 全程 console error / pageerror / 404 / requestfailed 监控
 */
import { createRequire } from 'node:module';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';

const require = createRequire(import.meta.url);
const pw = require('C:/Users/27912/AppData/Roaming/npm/node_modules/@playwright/cli/node_modules/playwright');

const args = process.argv.slice(2);
const URL = args.find(a => a.startsWith('http')) || 'https://achanzi.github.io/dice-battle/';
const outIdx = args.indexOf('--out');
const OUT = path.resolve(outIdx >= 0 ? args[outIdx + 1] : 'screenshots/web_online');
fs.mkdirSync(OUT, { recursive: true });
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'wbacc-'));

const report = {
  url: URL, startedAtMs: Date.now(), startedAt: new Date().toISOString(), checks: [], consoleErrors: [], pageErrors: [],
  failedRequests: [], timings: {}, matrix: [], engineLogs: [], rounds: {},
};
let shotSeq = 0;
function check(name, ok, detail = '') {
  report.checks.push({ name, ok, detail: String(detail).slice(0, 400) });
  console.log(`${ok ? 'PASS' : 'FAIL'} ${name}${detail ? ' | ' + String(detail).slice(0, 220) : ''}`);
}
async function shot(page, name) {
  shotSeq += 1;
  const f = path.join(OUT, `${String(shotSeq).padStart(2, '0')}_${name}.png`);
  await page.screenshot({ path: f });
  console.log(`shot: ${path.basename(f)}`);
  return f;
}

// --- 页面内像素分析（WebGL readPixels + 连通域，仅回传 JSON） ----------------
// 判据与配色语义与早期 numpy/scipy 版本完全一致；改为在页面内执行后，
// 单帧从「CDP 截图 628ms + Python 分析 532ms」降到 ~100ms，且无需临时文件。
const ANALYZE_JS = `(() => {
function comps(g, W, H, lo, hi, rect, minarea, close, tol) {
  let x0 = Math.max(0, rect[0]-2), y0 = Math.max(0, rect[1]-2);
  let x1 = Math.min(W-1, rect[2]+2), y1 = Math.min(H-1, rect[3]+2);
  const sw = x1-x0+1, sh = y1-y0+1;
  let m = new Uint8Array(sw*sh);
  const vals = Array.isArray(lo) ? lo : [lo];
  for (let y=0; y<sh; y++) {
    const row = (y+y0)*W + x0;
    for (let x=0; x<sw; x++) {
      const v = g[row+x];
      let ok = false;
      if (tol) { for (let k=0; k<vals.length; k++) if (Math.abs(v-vals[k]) <= tol) { ok=true; break; } }
      else ok = (v >= lo && v <= hi);
      m[y*sw+x] = ok ? 1 : 0;
    }
  }
  if (close) {
    const d = new Uint8Array(sw*sh);
    for (let y=0; y<sh; y++) for (let x=0; x<sw; x++) {
      let v = 0;
      for (let dy=-1; dy<=1 && !v; dy++) {
        const yy = y+dy; if (yy<0 || yy>=sh) continue;
        for (let dx=-1; dx<=1; dx++) {
          const xx = x+dx; if (xx<0 || xx>=sw) continue;
          if (m[yy*sw+xx]) { v=1; break; }
        }
      }
      d[y*sw+x] = v;
    }
    const e = new Uint8Array(sw*sh);
    for (let y=0; y<sh; y++) for (let x=0; x<sw; x++) {
      let v = 1;
      for (let dy=-1; dy<=1 && v; dy++) {
        const yy = y+dy;
        if (yy<0 || yy>=sh) { v=0; break; }
        for (let dx=-1; dx<=1; dx++) {
          const xx = x+dx;
          if (xx<0 || xx>=sw || !d[yy*sw+xx]) { v=0; break; }
        }
      }
      e[y*sw+x] = v;
    }
    m = e;
  }
  const lab = new Int32Array(sw*sh), stack = new Int32Array(sw*sh), out = [];
  for (let s=0; s<m.length; s++) {
    if (!m[s] || lab[s]) continue;
    let sp = 0; stack[sp++] = s; lab[s] = 1;
    let area = 0, minx = sw, maxx = 0, miny = sh, maxy = 0;
    while (sp) {
      const q = stack[--sp], qy = (q/sw)|0, qx = q - qy*sw;
      area++;
      if (qx<minx) minx=qx; if (qx>maxx) maxx=qx;
      if (qy<miny) miny=qy; if (qy>maxy) maxy=qy;
      if (qx>0)    { const n=q-1;  if (m[n] && !lab[n]) { lab[n]=1; stack[sp++]=n; } }
      if (qx<sw-1) { const n=q+1;  if (m[n] && !lab[n]) { lab[n]=1; stack[sp++]=n; } }
      if (qy>0)    { const n=q-sw; if (m[n] && !lab[n]) { lab[n]=1; stack[sp++]=n; } }
      if (qy<sh-1) { const n=q+sw; if (m[n] && !lab[n]) { lab[n]=1; stack[sp++]=n; } }
    }
    if (area >= minarea) {
      const bx0=minx+x0, by0=miny+y0, bx1=maxx+x0, by1=maxy+y0;
      out.push({box:[bx0,by0,bx1,by1], w:bx1-bx0+1, h:by1-by0+1,
                x:(bx0+bx1)>>1, y:(by0+by1)>>1, area});
    }
  }
  out.sort((a,b) => b.area - a.area);
  return out;
}
function stats(g, W, box, pad) {
  let mx = 0, ink120 = 0, ink150 = 0, sum = 0, n = 0;
  const y0 = box[1]+pad, y1 = box[3]-pad, x0 = box[0]+pad, x1 = box[2]-pad;
  for (let y=y0; y<=y1; y++) for (let x=x0; x<=x1; x++) {
    const v = g[y*W+x];
    if (v > mx) mx = v;
    if (v >= 120) ink120++;
    if (v >= 150) ink150++;
    sum += v; n++;
  }
  return {maxInk: mx, ink120, ink150, fill: n ? sum/n : 0};
}
// 按行/列暗像素带切分等距按钮（小分辨率下按钮间隙仅 2~3px，
// 3×3 闭运算会把相邻按钮粘连，故这里不做闭运算，直接按间隙切分）。
function bands1d(counts, thr, mergeGap) {
  const active = [];
  for (let i=0; i<counts.length; i++) active.push(counts[i] > thr ? 1 : 0);
  const out = [];
  let st = -1;
  for (let i=0; i<=active.length; i++) {
    const on = i < active.length && active[i];
    if (on && st < 0) st = i;
    if (!on && st >= 0) {
      const b = [st, i-1];
      if (out.length && b[0] - out[out.length-1][1] <= mergeGap) out[out.length-1][1] = b[1];
      else out.push(b);
      st = -1;
    }
  }
  return out;
}
function detectOps(g, W, H) {
  // M4-2a：下界由 0.92 放到 0.98。详情面板 fit_content 会随选中英雄文字行数变高，
  // 把操作列整体下移；第 13 回合实测第 6 个按钮落在 y645–675，而 0.92*720=662
  // 正好把它截断成 18px（< 0.025H 门槛）被丢弃 → ops=5 → advanceReplay 永远
  // continue → result=timeout（build/probe16.log 逐行灰度确证）。
  const x0 = Math.floor(W*0.90), y0 = Math.floor(H*0.30), y1 = Math.floor(H*0.98);
  const sw = W - x0, sh = y1 - y0 + 1;
  const m = new Uint8Array(sw*sh);
  for (let y=0; y<sh; y++) for (let x=0; x<sw; x++)
    { const v = g[(y+y0)*W + (x+x0)]; m[y*sw+x] = (v>=38 && v<=74) ? 1 : 0; }
  const rc = new Int32Array(sh);
  for (let y=0; y<sh; y++) { let s=0; for (let x=0; x<sw; x++) s+=m[y*sw+x]; rc[y]=s; }
  let mx = 0; for (let i=0;i<sh;i++) if (rc[i]>mx) mx=rc[i];
  if (!mx) return [];
  const merged = bands1d(rc, mx*0.2, 2), cand = [];
  for (const [sy0,sy1] of merged) {
    const ys0 = sy0+y0, ys1 = sy1+y0, h = ys1-ys0+1;
    if (h <= H*0.025 || h >= H*0.063) continue;
    let bx0 = sw, bx1 = -1;
    for (let x=0; x<sw; x++) {
      let s=0; for (let y=sy0; y<=sy1; y++) s+=m[y*sw+x];
      if (s>0) { if (x<bx0) bx0=x; if (x>bx1) bx1=x; }
    }
    if (bx1 < 0) continue;
    const ax0 = bx0+x0, ax1 = bx1+x0, w = ax1-ax0+1;
    if (w <= W*0.06 || w >= W*0.11 || ax0 <= W*0.90) continue;
    cand.push({box:[ax0,ys0,ax1,ys1], w, h, x:(ax0+ax1)>>1, y:(ys0+ys1)>>1});
  }
  // M4-2a：禁用按钮的文字是暗灰 142，会把该行 38–74 计数从 109 压到 32
  // （1280×720 实测 build/probe16.log y554–555、y589、y597），低于阈值 mx*0.2
  // 时整行判空，于是一个 31px 按钮被文字行劈成 11px + 7px 两段 → ops 数量 != 6，
  // advanceReplay 因 ops.length!==6 永远 continue，最终 result=timeout。
  // 修法：把「间距 <= 3px 且合并后高度仍在按钮范围内」的相邻碎片并回一个按钮。
  // 真实按钮间隙实测 4px（y501–504 等），故 3px 上限不会把两个按钮粘起来。
  const glue = [];
  for (const c of cand) {
    const last = glue[glue.length-1];
    if (last && c.box[1] - last.box[3] <= 3) {
      const nh = c.box[3] - last.box[1] + 1;
      if (nh > H*0.025 && nh < H*0.063) {
        last.box[3] = c.box[3];
        last.h = nh; last.y = (last.box[1]+last.box[3])>>1;
        last.box[0] = Math.min(last.box[0], c.box[0]);
        last.box[2] = Math.max(last.box[2], c.box[2]);
        last.w = last.box[2]-last.box[0]+1; last.x = (last.box[0]+last.box[2])>>1;
        continue;
      }
    }
    glue.push(c);
  }
  let chosen = glue;
  if (glue.length > 6) {
    let best = null;
    for (let st=0; st<=glue.length-6; st++) {
      const grp = glue.slice(st,st+6), gaps = grp.slice(1).map((c,i)=>c.y-grp[i].y);
      const spread = Math.max(...gaps)-Math.min(...gaps);
      if (!best || spread < best[0]) best = [spread, grp];
    }
    if (best && best[0] <= Math.max(4, H*0.015)) chosen = best[1];
  }
  for (const c of chosen) {
    const s = stats(g, W, c.box, 3);
    c.fill = s.fill; c.maxInk = s.maxInk; c.ink = s.ink150;
    c.enabled = s.maxInk >= 190;
  }
  return chosen;
}
// M4-2a：英雄卡片 4 列 × 3 行。改用行/列投影切分，不再用连通域 + 闭运算。
// 原因（build/probe_grid14.mjs 实测 1280×720 第 4 回合）：卡片行间隙 y162–167
// 主体灰度 77（血条底色），本应把上下两张卡片断开；但阵亡卡片（底色 61）顶部
// 抗锯齿在间隙里留下 1~5px 的 41/53/63 杂色，3×3 闭运算膨胀后桥接了 6px 间隙，
// 使最右列 row0+row1 粘成 [1005,62,1278,267]（h=206），4×3 聚类失败 → grid=0。
// 投影法按「整行/整列的暗像素总数」切分，零星杂色远低于阈值，天然免疫。
// 血条填充色 126 必须计入卡片内部，否则血条那 6 行会把卡片行带切成两半。
function detectGrid(g, W, H) {
  const y0 = Math.floor(H*0.06), y1 = Math.floor(H*0.56), sh = y1-y0+1;
  const inCard = v => (v >= 38 && v <= 70) || (v >= 120 && v <= 132);
  const rc = new Int32Array(sh);
  for (let y=0; y<sh; y++) { let s=0; for (let x=0; x<W; x++) if (inCard(g[(y+y0)*W+x])) s++; rc[y]=s; }
  let rmx = 0; for (let i=0;i<sh;i++) if (rc[i]>rmx) rmx=rc[i];
  if (!rmx) return {};
  const rb = bands1d(rc, rmx*0.5, 2)
    .map(([a,b]) => [a+y0, b+y0])
    .filter(([a,b]) => b-a+1 > H*0.07 && b-a+1 < H*0.20);
  if (rb.length !== 3) return {};
  const grid = {};
  for (let ri=0; ri<3; ri++) {
    const [ry0, ry1] = rb[ri], rh = ry1-ry0+1;
    const cc = new Int32Array(W);
    for (let x=0; x<W; x++) { let s=0; for (let y=ry0; y<=ry1; y++) if (inCard(g[y*W+x])) s++; cc[x]=s; }
    const cb = bands1d(cc, rh*0.5, 2).filter(([a,b]) => b-a+1 > W*0.15 && b-a+1 < W*0.30);
    if (cb.length !== 4) return {};
    for (let ci=0; ci<4; ci++) {
      const [cx0, cx1] = cb[ci], box = [cx0, ry0, cx1, ry1];
      const ink = stats(g, W, box, 6).ink150;
      grid[ci+'_'+ri] = {x:(cx0+cx1)>>1, y:(ry0+ry1)>>1, box, ink, alive: ink >= 350};
    }
  }
  return grid;
}
function detectDice(g, W, H) {
  const x1 = Math.floor(W*0.28), y0 = Math.floor(H*0.42), y1 = Math.floor(H*0.75);
  const sw = x1+1, sh = y1-y0+1;
  const m = new Uint8Array(sw*sh);
  for (let y=0; y<sh; y++) for (let x=0; x<sw; x++)
    { const v = g[(y+y0)*W + x]; m[y*sw+x] = (v>=38 && v<=74) ? 1 : 0; }
  const rc = new Int32Array(sh);
  for (let y=0; y<sh; y++) { let s=0; for (let x=0; x<sw; x++) s+=m[y*sw+x]; rc[y]=s; }
  let mx = 0; for (let i=0;i<sh;i++) if (rc[i]>mx) mx=rc[i];
  if (!mx) return [];
  const merged = bands1d(rc, mx*0.2, 2);
  let best = null;
  for (const [sy0,sy1] of merged) {
    const ys0 = sy0+y0, ys1 = sy1+y0, h = ys1-ys0+1;
    if (h <= H*0.025 || h >= H*0.09) continue;
    const cc = new Int32Array(sw);
    for (let x=0; x<sw; x++) { let s=0; for (let y=sy0; y<=sy1; y++) s+=m[y*sw+x]; cc[x]=s; }
    let bx0 = sw, bx1 = -1;
    for (let x=0; x<sw; x++) if (cc[x]>0) { if (x<bx0) bx0=x; if (x>bx1) bx1=x; }
    if (bx1 < 0 || bx1-bx0+1 <= W*0.15) continue;
    const gaps = [];
    let st = -1;
    for (let x=bx0; x<=bx1; x++) {
      if (cc[x]===0 && st<0) st=x;
      if (cc[x]>0 && st>=0) { gaps.push([st,x-1]); st=-1; }
    }
    if (!best || gaps.length > best[0]) best = [gaps.length, bx0, bx1, ys0, ys1, gaps];
  }
  if (!best || best[0] < 5) return [];
  const [, bx0, bx1, ys0, ys1, gaps] = best;
  const segs = [];
  let cur = bx0;
  for (const [g0,g1] of gaps.slice(0,5)) { segs.push([cur,g0-1]); cur = g1+1; }
  segs.push([cur,bx1]);
  const out = [];
  for (let i=0; i<Math.min(6,segs.length); i++) {
    const [ax0,ax1] = segs[i], box = [ax0,ys0,ax1,ys1];
    const s = stats(g, W, box, 3);
    out.push({box, w:ax1-ax0+1, h:ys1-ys0+1, x:(ax0+ax1)>>1, y:(ys0+ys1)>>1,
              v:i+1, fill:s.fill, maxInk:s.maxInk, enabled:s.maxInk>=190});
  }
  return out;
}
// M4-2a：锁定确认层按钮。确认框用不透明深色底（灰度 31），框内按钮填充比底色更暗。
// 1280×720 实测（build/probe_confirm4.mjs）：面板底 31、按钮填充 27、亮边框 165、
// 「确认锁定」68×31 @x604、「再改改」53×31 @x681，同一行 y=388。
// 注意不能沿用操作列的 38–74：那是战场按钮的填充色，确认层按钮比它更暗，
// 用旧区间会永远识别不到（曾导致「点锁定弹出确认层」误判 FAIL）。
// 判据：中部横带内、同一行（y 差 <= 6px）、左右并排的两个小按钮。
function detectConfirm(g, W, H) {
  const y0 = Math.floor(H*0.35), y1 = Math.floor(H*0.72);
  const c = comps(g,W,H,22,30,[Math.floor(W*0.25),y0,Math.floor(W*0.75),y1],
                  Math.floor(W*H*0.0006),true,0)
    // 面积下限排除文字笔画碎片：真按钮填充率 >65%（68×31 中 1520px 为 27）
    .filter(b => b.w>W*0.035 && b.w<W*0.14 && b.h>H*0.025 && b.h<H*0.065 && b.w>b.h
              && b.area >= b.w*b.h*0.6)
    .sort((a,b)=>a.x-b.x);
  for (let i=0;i+1<c.length;i++) {
    const gap = c[i+1].box[0] - c[i].box[2];
    // 同行、左右并排、间隙接近 HBox separation(16px)：排除战场上凑巧同高的两张卡片
    if (Math.abs(c[i].y-c[i+1].y) <= Math.max(4, H*0.008) && c[i+1].x-c[i].x > W*0.05
        && gap >= Math.max(4, W*0.004) && gap <= W*0.03) {
      const pair = [c[i], c[i+1]];
      for (const b of pair) { const s = stats(g,W,b.box,3); b.maxInk=s.maxInk; b.enabled=s.maxInk>=190; }
      return {ok:true, buttons:pair.map(b=>({x:b.x,y:b.y,box:b.box,enabled:b.enabled}))};
    }
  }
  return {ok:false, buttons:[]};
}
window.__analyzeFrame = function(light) {
  const c = document.querySelector('#canvas');
  if (!c) return null;
  const gl = c.getContext('webgl2');
  if (!gl) return null;
  const W = c.width, H = c.height;
  const px = new Uint8Array(W*H*4);
  gl.readPixels(0, 0, W, H, gl.RGBA, gl.UNSIGNED_BYTE, px);
  const g = new Uint8Array(W*H);
  for (let y=0; y<H; y++) {
    const src = (H-1-y)*W*4, dst = y*W;
    for (let x=0; x<W; x++) { const k = src+x*4; g[dst+x] = (px[k]+px[k+1]+px[k+2])/3 | 0; }
  }
  const res = {w: W, h: H};

  // 结果面板：M4-2a 起面板改用不透明深色底（灰度 31），框内按钮填充 27。
  // 1280×720 实测（build/probe18.log 失败面板逐行灰度）：两按钮 216×31，
  // y461–491 / y500–530（间隙 8px = VBox separation），面板底 31、亮边框 165。
  // 胜利面板三按钮 164×31（build/probe_panel9.mjs）。
  // 注意 comps 的第 9 参 tol 是「以 lo 为中心的容差」，不是区间：
  // 旧写法 comps(...,22,30,...,tol=2) 实际只匹配 20–24，27/31 全部落空 → panel 永远 null。
  // 这里改为区间模式（tol=0），闭运算关闭以免把 8px 间隙桥接后两按钮粘成一块。
  const pb = comps(g,W,H,24,29,[Math.floor(W*0.30),Math.floor(H*0.15),Math.floor(W*0.75),Math.floor(H*0.90)],
                   Math.floor(W*H*0.002),false,0)
    .filter(c => c.w>W*0.08 && c.w<W*0.22 && c.h>H*0.028 && c.h<H*0.055 && c.w>c.h
              && c.area >= c.w*c.h*0.6)
    .sort((a,b) => a.y-b.y);
  let panel = null;
  if (pb.length >= 2) {
    const ys = pb.map(c=>c.y), gaps = ys.slice(1).map((v,i)=>v-ys[i]);
    const ws = pb.map(c=>c.w), hs = pb.map(c=>c.h);
    // 等距 + 同宽同高：排除战场上凑巧同列的英雄卡片（卡片高 >0.055H 已被上面滤掉）
    if (Math.max(...gaps) - Math.min(...gaps) <= Math.max(3, H*0.01)
        && Math.max(...ws) - Math.min(...ws) <= Math.max(3, W*0.006)
        && Math.max(...hs) - Math.min(...hs) <= Math.max(2, H*0.004)) {
      panel = {buttons: pb.map(c=>({x:c.x,y:c.y,box:c.box})), count: pb.length,
               box: [Math.min(...pb.map(c=>c.box[0])), pb[0].box[1],
                     Math.max(...pb.map(c=>c.box[2])), pb[pb.length-1].box[3]]};
    }
  }
  res.panel = panel;

  // M4-2a：锁定确认层（全屏半透明遮罩 + 居中两按钮「确认锁定」「再改改」）。
  // 与结果面板的区别：确认层两按钮横向并排（同一行），结果面板纵向堆叠。
  res.confirm = detectConfirm(g, W, H);
  // 遮罩把背景整体压暗，会把原本明亮的操作列/骰子池压进 38–74 判据区间造成误识别。
  // 确认层激活时背景一律不可点，故背景类判据直接置空，避免脚本误判为可操作。
  if (res.confirm.ok) {
    res.ops = []; res.dice = []; res.skillBtns = []; res.cards = []; res.grid = {};
    return res;
  }
  res.ops = detectOps(g, W, H);
  if (light) return res;

  // 选关关卡卡
  const cards = comps(g,W,H,[58,46],0,[0,0,W-1,H-1],Math.floor(W*H*0.012),false,2)
    .filter(c => c.w>W*0.18 && c.h>H*0.20 && c.box[1]>H*0.15)
    .map(c => { const s = stats(g, W, c.box, 10);
                c.fill = s.fill; c.ink = s.ink120; c.locked = s.ink120 < 50; return c; })
    .sort((a,b) => a.x-b.x);
  res.cards = cards.slice(0,3);

  // 英雄卡片 4 列 × 3 行（投影法，见 detectGrid 注释）
  res.grid = detectGrid(g, W, H);

  res.dice = detectDice(g, W, H);

  // 顶部按钮
  const top = comps(g,W,H,38,74,[Math.floor(W*0.75),0,W-1,Math.floor(H*0.07)],
                    Math.floor(W*H*0.0008),true,0)
    .filter(c => c.w>W*0.03 && c.h<H*0.07).sort((a,b)=>a.x-b.x);
  for (const c of top) {
    const s = stats(g, W, c.box, 3);
    c.fill = s.fill; c.maxInk = s.maxInk; c.enabled = s.maxInk >= 190;
  }
  res.top = top;

  // 普攻/技能切换按钮
  let sk = comps(g,W,H,28,74,[Math.floor(W*0.22),Math.floor(H*0.52),Math.floor(W*0.45),Math.floor(H*0.85)],
                 Math.floor(W*H*0.0006),true,0)
    .filter(c => c.w>W*0.022 && c.w<W*0.06 && c.h>H*0.025 && c.h<H*0.065 && c.w>c.h)
    .sort((a,b)=>a.x-b.x);
  if (sk.length===2 && Math.abs(sk[0].y-sk[1].y) > Math.max(4,H*0.015)) sk = [];
  sk = sk.slice(0,2);
  for (const c of sk) {
    const s = stats(g, W, c.box, 3);
    c.maxInk = s.maxInk; c.fill = s.fill;
    c.selected = s.fill < 40;
    c.enabled = s.maxInk >= 190 || c.selected;
  }
  res.skillBtns = sk;

  let hint = 0;
  const hy0=Math.floor(H*0.005), hy1=Math.floor(H*0.045), hx0=Math.floor(W*0.28), hx1=Math.floor(W*0.74);
  for (let y=hy0;y<hy1;y++) for (let x=hx0;x<hx1;x++) if (g[y*W+x]>=150) hint++;
  res.hintInk = hint;
  return res;
};
})();`;

let frameSeq = 0;
const TIMING = { grab: 0, rounds: 0 };
async function frame(page) {
  frameSeq += 1;
  const t0 = Date.now();
  const a = await page.evaluate(() => window.__analyzeFrame(false));
  TIMING.grab += Date.now() - t0;
  return a;
}

async function tap(page, pt) {
  if (!pt) throw new Error('tap: 缺少坐标');
  await page.mouse.click(pt.x, pt.y);
}

// 卡片列索引 → 槽位：GridContainer 每行 [左列 4/5/6, 右列 1/2/3]
// 敌方占列 0,1（左半区），我方占列 2,3（右半区）；列 1,2 为中线两侧
function slotPt(a, side, slot) {
  const row = (slot <= 3 ? slot : slot - 3) - 1;
  const base = side === 'L' ? 0 : 2;
  const col = base + (slot <= 3 ? 1 : 0);
  return a.grid[`${col}_${row}`];
}
const OPS = ['undo', 'clear', 'auto', 'lock', 'next', 'playall'];
function opPt(a, name) {
  const i = OPS.indexOf(name);
  if (a.ops.length === 6) return a.ops[i];
  return null;
}

async function waitIdle(page, ms = 250) { await page.waitForTimeout(ms); }

async function probe(page) {
  const t0 = Date.now();
  const r = await page.evaluate(() => window.__analyzeFrame(true));
  TIMING.grab += Date.now() - t0;
  return r;
}

/** M4-2a：点「锁定回合」后必须再点确认层的「确认锁定」才真正结算。
 *  返回 'confirmed' | 'no-confirm' | 'timeout'。 */
async function confirmLock(page) {
  for (let i = 0; i < 40; i++) {
    const p = await probe(page);
    if (p.confirm && p.confirm.ok) {
      const ok = p.confirm.buttons[0];
      if (!ok.enabled) return 'no-confirm';
      await page.mouse.click(ok.x, ok.y);
      await waitIdle(page, 250);
      return 'confirmed';
    }
    // 无确认层却已进结算（旧版兼容）
    if (p.ops.length === 6 && p.ops[4].maxInk >= 190) return 'confirmed';
    await waitIdle(page, 100);
  }
  return 'timeout';
}

/** 等到结果面板出现或回到准备阶段。返回 'end' | 'prepare' | 'timeout'
 *
 *  M4-2a 重写：改为「手动单步为主，自动播放只开一次且不再关闭」。
 *  旧实现的 Bug（实测 build/probe8_rerun.log + probe8_result.png）：
 *  循环里只要 nextOn 就点「下一步」，而 _on_play_all 是开关
 *  （BattleView.gd:778 `_autoplay = not _autoplay`），ops[5] 在播放中显示
 *  「暂停播放」。旧代码把它当「自动播放」反复点击 → 开→关→开→关，
 *  第 13 回合卡在 0/21 帧永不推进，最终 result=timeout。
 *  现在：nextOn 为真才点下一步（播放中 next 被禁用，见 BattleView.gd:564），
 *  仅当「自动播放未开且下一步也不可用」时才补点一次 ops[5]。 */
async function advanceReplay(page, label) {
  let p = await probe(page);
  if (p.panel) return 'end';
  for (let i = 0; i < 900; i++) {
    if (p.panel) return 'end';
    if (p.ops.length === 6) {
      const autoOn = p.ops[2].maxInk >= 190, nextOn = p.ops[4].maxInk >= 190;
      if (autoOn && !nextOn) return 'prepare';
      if (nextOn) {
        await page.mouse.click(p.ops[4].x, p.ops[4].y);
      } else if (p.ops[5].maxInk >= 190) {
        // 自动播放未开：开一次。之后 nextOn 会变 false，不会再走到这里。
        await page.mouse.click(p.ops[5].x, p.ops[5].y);
      }
    }
    await waitIdle(page, 120);
    p = await probe(page);
  }
  return 'timeout';
}

/** 参谋打一回合 */
async function advisorRound(page) {
  // 参谋回合只需操作列：一次整屏分析同时拿到 ops 与技能按钮行坐标。
  // 详情面板 fit_content 会改变 ops 的 y，故「参谋」点击后需重取一次。
  const a = await frame(page);
  if (a.ops.length !== 6) return 'no-ops';
  if (!a.ops[2].enabled) return 'no-ops';
  await tap(page, a.ops[2]);                        // 自动分配(参谋)
  await waitIdle(page, 300);
  const b = await frame(page);
  if (b.ops.length !== 6) return 'no-ops';
  if (!b.ops[3].enabled) return 'lock-disabled';
  await tap(page, b.ops[3]);                        // 锁定回合 → 弹确认层
  await waitIdle(page, 300);
  const cf = await confirmLock(page);               // M4-2a：确认锁定
  if (cf !== 'confirmed') return `confirm-${cf}`;
  return await advanceReplay(page);
}

async function playAdvisor(page, label, stageIdx, maxRounds = 30) {
  for (let r = 0; r < maxRounds; r++) {
    const res = await advisorRound(page);
    if (res === 'end') {
      const a = await frame(page);
      report.rounds[label] = r + 1;
      const cls = classifyPanel(a);
      if (cls !== 'two-button') return cls;
      const rr = await resolveTwoButton(page, stageIdx);
      report.resolved = report.resolved || {};
      report.resolved[label] = rr;
      return rr.result;
    }
    console.log(`${label} r${r + 1}: ${res}`);
    if (res !== 'prepare') return res;
  }
  return 'round-limit';
}

/** 结果面板分类（仅凭按钮数，胜负由后续解锁行为交叉验证）：
 *  3 按钮 = 下一关/再战本关/返回选关 → 胜利且存在下一关；
 *  2 按钮 = 再战本关/返回选关 → 失败/平局，或末关胜利（无下一关）。 */
function classifyPanel(a) {
  if (!a.panel) return 'no-panel';
  const n = a.panel.count;
  if (n >= 3) return 'win';
  if (n === 2) return 'two-button';
  return `unknown(n=${n})`;
}

/** 两按钮面板歧义消解：返回选关看下一关是否解锁。
 *  stageIdx 为刚打的关卡下标；返回 {result, backOk} */
async function resolveTwoButton(page, stageIdx) {
  const ok = await backToSelect(page);
  if (!ok) return { result: 'back-failed', backOk: false };
  const a = await frame(page);
  if (stageIdx >= 2) return { result: 'win-final', backOk: true, atSelect: true };
  const next = a.cards[stageIdx + 1];
  return { result: next && !next.locked ? 'win' : 'lose', backOk: true, atSelect: true };
}

/** 故意打输第 1 关（不新增玩法，仅利用既有规则构造必败方案）：
 *  - R3 磐石·岳 / R4 圣盾·辉（守护）与 R5 回春·芷（辅助）：能量足够时放
 *    磐石壁 / 庇护光环 / 回春术——三者 targetSide=ally，零伤害输出；
 *  - R1 破阵·烬 / R2 雷鸣·铮（输出）：普攻指向敌方先锋（L1/L2/L5），
 *    角色克制 输出→先锋 = ×0.5（rules_config.role_counter），且分配最低骰；
 *  - R6 疾锋·岚（先锋）：普攻指向敌方守护 L4（先锋→守护 ×1.0），最低骰。
 *  实测对照：全员集火守护的“反序骰”方案反而会赢（第 9 回合三星），故改用本方案。 */
async function playLose(page, maxRounds = 30) {
  const SUPPORT = [3, 4, 5];          // 守护/守护/辅助 → 友方技能，零输出
  const LOW_DIE = { 1: 1, 2: 2, 6: 3, 3: 4, 4: 5, 5: 6 }; // 输出位拿最低骰
  const ENEMY_TARGET = { 1: 1, 2: 2, 6: 4 };               // 输出→先锋(被克)，先锋→守护
  for (let r = 0; r < maxRounds; r++) {
    let a = await frame(page);
    if (a.panel) return classifyPanel(a);
    if (a.dice.length !== 6) return 'no-dice';
    const alive = [1, 2, 3, 4, 5, 6].filter(i => { const c = slotPt(a, 'R', i); return c && c.alive; });
    if (!alive.length) return 'all-dead';
    const order = alive.slice().sort((x, y) => LOW_DIE[x] - LOW_DIE[y]);
    const enemyAlive = [1, 2, 3, 4, 5, 6].filter(t => { const c = slotPt(a, 'L', t); return c && c.alive; });
    // 注意：详情面板 fit_content=true（BattleView.gd:203）会随选中英雄的文字行数
    // 改变高度，把下方骰子池/技能行/操作列整体上下推移（实测可达 24px）。
    // 故每次点击前都重新取坐标，绝不跨步复用。
    for (const i of order) {
      a = await frame(page);
      const d = a.dice.find(x => x.enabled);
      if (!d) return `no-die-for-R${i}`;
      await tap(page, d);
      await waitIdle(page, 70);
      a = await frame(page);
      const rp = slotPt(a, 'R', i);
      if (!rp) return 'no-locator';
      await tap(page, rp);
      await waitIdle(page, 90);
      a = await frame(page);
      // 校验分配生效：该骰应变为已用（禁用）
      if (a.dice.length === 6 && a.dice[d.v - 1].enabled) return `assign-failed-R${i}-die${d.v}`;
      if (SUPPORT.includes(i) && a.skillBtns.length === 2
          && a.skillBtns[1].enabled && !a.skillBtns[1].selected) {
        // 放友方护盾/治疗：零伤害
        await tap(page, a.skillBtns[1]);
        await waitIdle(page, 90);
        const b = await frame(page);
        const ally = slotPt(b, 'R', i === 5 ? 1 : i);
        if (ally) { await tap(page, ally); await waitIdle(page, 70); }
        continue;
      }
      const want = ENEMY_TARGET[i] || 4;
      const pick = [want, ...enemyAlive].find(t => enemyAlive.includes(t));
      const b = await frame(page);
      const lp = pick ? slotPt(b, 'L', pick) : null;
      if (lp) { await tap(page, lp); await waitIdle(page, 70); }
    }
    const p0 = await probe(page);
    if (p0.ops.length !== 6) return 'no-ops';
    if (p0.ops[3].maxInk < 190) return 'lock-disabled';
    await page.mouse.click(p0.ops[3].x, p0.ops[3].y);
    await waitIdle(page, 300);
    const cf = await confirmLock(page);             // M4-2a：确认锁定
    if (cf !== 'confirmed') return `confirm-${cf}`;
    const res = await advanceReplay(page);
    if (r % 5 === 0 || res !== 'prepare') console.log(`lose r${r + 1}: ${res} @${((Date.now() - report.startedAtMs)/1000).toFixed(0)}s shot=${TIMING.shot}ms ana=${TIMING.analyze}ms probe=${TIMING.probe}ms frames=${frameSeq}`);
    if (res === 'end') {
      report.rounds['lose_stage1'] = r + 1;
      const cls = classifyPanel(await frame(page));
      if (cls !== 'two-button') return cls;
      const rr = await resolveTwoButton(page, 0);
      report.resolved = report.resolved || {};
      report.resolved['lose_stage1'] = rr;
      return rr.result;
    }
    if (res !== 'prepare') return res;
  }
  return 'round-limit';
}

async function backToSelect(page) {
  let a = await frame(page);
  // 结果面板最后一个按钮 = 返回选关
  if (a.panel && a.panel.buttons.length) {
    await tap(page, a.panel.buttons[a.panel.buttons.length - 1]);
    await waitIdle(page, 800);
    a = await frame(page);
    if (a.cards.length === 3) return true;
  }
  const back = a.top[a.top.length - 1];
  if (back && back.enabled) { await tap(page, back); await waitIdle(page, 800); }
  const b = await frame(page);
  return b.cards.length === 3;
}

async function enterStage(page, idx) {
  const a = await frame(page);
  const c = a.cards[idx];
  if (!c) return false;
  await tap(page, c);
  await waitIdle(page, 900);
  const b = await frame(page);
  return b.cards.length === 0 && b.dice.length === 6;
}

async function waitFirstFrame(page, timeoutMs = 300000) {
  const t0 = Date.now();
  await page.waitForSelector('#canvas', { timeout: timeoutMs });
  while (Date.now() - t0 < timeoutMs) {
    const lit = await page.evaluate(() => {
      const c = document.querySelector('#canvas');
      if (!c) return false;
      const gl = c.getContext('webgl2');
      if (!gl) return false;
      const px = new Uint8Array(400);
      gl.readPixels(Math.floor(c.width / 2), Math.floor(c.height / 2), 10, 10, gl.RGBA, gl.UNSIGNED_BYTE, px);
      return px.some(v => v > 10);
    });
    if (lit) return Date.now() - t0;
    await page.waitForTimeout(100);
  }
  throw new Error('首帧等待超时');
}

async function boot(page) {
  const t = await waitFirstFrame(page);
  await page.waitForTimeout(1200);
  return t;
}

/** 通过选关界面既有的「战斗回放速度」下拉框选「快速」（SaveService.replaySpeed=fast，
 *  0.1s/帧），把结算回放时间压到原来的 ~1/3；存档仍为全新存档（clearedStages={}）。 */
async function setFastReplay(page, w = 1280, h = 720) {
  await page.mouse.click(Math.round(w * 0.3947), Math.round(h * 0.9458)); // 下拉框
  await waitIdle(page, 300);
  await page.mouse.click(Math.round(w * 0.3947), Math.round(h * 0.9764)); // 快速
  await waitIdle(page, 400);
}

/** 直读 IndexedDB /userfs 中 Emscripten IDBFS 的存档 JSON 文本 */
async function readSaveText(page) {
  return await page.evaluate(async () => await new Promise(resolve => {
    const req = indexedDB.open('/userfs');
    req.onsuccess = () => {
      const db = req.result;
      try {
        const g = db.transaction(['FILE_DATA'], 'readonly').objectStore('FILE_DATA').getAll();
        g.onsuccess = () => {
          // IDBFS 记录值只有 timestamp/mode/contents（无路径字段），且会保留
          // save.json 与 .bak/.tmp 的旧内容；按 timestamp 取最新的一条存档。
          let text = '', newest = -1;
          for (const v of g.result) {
            if (!v || !v.contents) continue;
            const ts = Number(v.timestamp || 0);
            const bytes = Object.keys(v.contents).sort((x, y) => x - y).map(k => v.contents[k]);
            const s = String.fromCharCode(...bytes);
            if (s.includes('clearedStages') && ts >= newest) { newest = ts; text = s; }
          }
          db.close(); resolve(text);
        };
        g.onerror = () => { db.close(); resolve(''); };
      } catch (e) { db.close(); resolve('ERR ' + e); }
    };
    req.onerror = () => resolve('OPEN_ERR');
  }));
}

/** Godot Web 的 user:// 经 IDBFS autoPersist 异步落盘（index.js queuePersist 用
 *  setTimeout(startPersist,0)），故胜利后刷新前需等存档真的写入 IndexedDB。 */
async function waitForSave(page, needle, timeoutMs = 15000) {
  const t0 = Date.now();
  while (Date.now() - t0 < timeoutMs) {
    const s = await readSaveText(page);
    if (s.includes(needle)) return { ok: true, ms: Date.now() - t0, text: s };
    await waitIdle(page, 200);
  }
  return { ok: false, ms: Date.now() - t0, text: await readSaveText(page) };
}

async function main() {
  // 本机直连 github.io 实测仅 ~58KB/s（200s 下不完 39.5MB wasm），
  // 走本机代理可达 ~4.6MB/s。Playwright 不读 HTTP(S)_PROXY 环境变量，需显式传入。
  const proxyUrl = process.env.HTTPS_PROXY || process.env.HTTP_PROXY || '';
  const launchOpts = { headless: true };
  if (proxyUrl && !process.env.WB_ACC_NO_PROXY) {
    launchOpts.proxy = { server: proxyUrl };
    console.log('using proxy:', proxyUrl);
  }
  const browser = await pw.chromium.launch(launchOpts);
  const context = await browser.newContext({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  // 注入页面内像素分析器（WebGL readPixels + 连通域）
  await context.addInitScript(ANALYZE_JS);
  // 提前钩 console，捕获引擎 banner（Godot 在页面脚本执行前就绑定 console.log）
  await context.addInitScript(() => {
    window.__logs = [];
    const o = console.log.bind(console);
    console.log = (...a) => { try { window.__logs.push(a.map(String).join(' ')); } catch {} o(...a); };
    const oe = console.error.bind(console);
    console.error = (...a) => { try { window.__logs.push('ERR ' + a.map(String).join(' ')); } catch {} oe(...a); };
  });
  const page = await context.newPage();
  page.on('console', m => { if (m.type() === 'error') report.consoleErrors.push(m.text()); });
  page.on('pageerror', e => report.pageErrors.push(String(e)));
  page.on('requestfailed', r => report.failedRequests.push({ url: r.url(), err: r.failure()?.errorText }));
  page.on('response', r => { if (r.status() >= 400) report.failedRequests.push({ url: r.url(), status: r.status() }); });

  // 1. 首屏
  const navStart = Date.now();
  await page.goto(URL, { waitUntil: 'load', timeout: 120000 });
  const ff = await boot(page);
  report.timings.firstFrameMs = ff;
  report.timings.navToFirstFrameMs = Date.now() - navStart;
  const allLogs = await page.evaluate(() => window.__logs || []);
  report.engineLogs = allLogs.filter(l => /Godot Engine|OpenGL API|Build configuration|WebGL/.test(l));
  check('WebGL 2.0 / Compatibility 渲染后端', report.engineLogs.some(l => l.includes('WebGL 2.0')),
    report.engineLogs.find(l => l.includes('OpenGL API')) || report.engineLogs.join(' | '));
  const gl2 = await page.evaluate(() => !!document.querySelector('#canvas').getContext('webgl2'));
  check('canvas 取得 webgl2 上下文', gl2);
  await shot(page, 'fresh_select');
  await setFastReplay(page);

  // 新存档：第2/3关锁定（卡片禁用色 46 vs 可点 61）
  let a = await frame(page);
  check('选关界面识别到 3 张关卡卡', a.cards.length === 3, JSON.stringify(a.cards.map(c => ({ box: c.box, fill: c.fill }))));
  const locked23 = a.cards.length === 3 && a.cards[1].locked && a.cards[2].locked;
  check('新存档第2/3关为锁定态（灰显禁用）', locked23, `ink=${a.cards.map(c => c.ink).join(',')} fill=${a.cards.map(c => c.fill.toFixed(0)).join(',')}`);
  const entered2 = await enterStage(page, 1);
  check('新存档点击第2关无法进入', !entered2);
  const entered3 = await enterStage(page, 2);
  check('新存档点击第3关无法进入', !entered3);
  await shot(page, 'fresh_locked_click');

  // 2. 第1关 → 故意输
  check('进入第1关', await enterStage(page, 0));
  await shot(page, 'stage1_prepare');

  // M4-2a：锁定前确认层（参谋给出完整方案 → 点锁定 → 确认层出现 → 取消 → 仍在准备阶段）
  {
    const a0 = await frame(page);
    if (a0.ops.length === 6 && a0.ops[2].enabled) {
      await tap(page, a0.ops[2]);
      await waitIdle(page, 300);
      const b0 = await frame(page);
      if (b0.ops.length === 6 && b0.ops[3].enabled) {
        await tap(page, b0.ops[3]);
        await waitIdle(page, 350);
        const c0 = await probe(page);
        check('点锁定弹出确认层（不直接结算）', !!(c0.confirm && c0.confirm.ok),
          JSON.stringify(c0.confirm && c0.confirm.buttons.map(b => b.box)));
        // 遮罩期间背景不可点：判据必须不把压暗后的操作列误认成可用按钮
        check('确认层打开时背景操作列不计为可用（遮罩拦鼠标）', c0.ops.length === 0,
          `ops=${c0.ops.length}`);
        await shot(page, 'lock_confirm_layer');
        if (c0.confirm && c0.confirm.ok) {
          await tap(page, c0.confirm.buttons[1]);   // 再改改
          await waitIdle(page, 300);
          const d0 = await probe(page);
          const stillPrep = d0.ops.length === 6 && d0.ops[2].maxInk >= 190 && !d0.panel;
          check('确认层「再改改」可取消并回到准备阶段', stillPrep,
            `confirm=${d0.confirm && d0.confirm.ok} auto=${d0.ops[2]?.maxInk} panel=${!!d0.panel}`);
        }
        const e0 = await frame(page);
        if (e0.ops.length === 6 && e0.ops[1].enabled) { await tap(page, e0.ops[1]); await waitIdle(page, 250); }
      }
    }
  }
  const loseRes = await playLose(page);
  check('故意打输第1关（失败面板）', loseRes === 'lose', `result=${loseRes}`);
  await shot(page, 'stage1_defeat_panel');
  if (loseRes !== 'lose') { await finish(browser, 1); return; }

  a = await frame(page);
  if (a.cards.length !== 3) check('失败后返回选关', await backToSelect(page));
  a = await frame(page);
  check('失败后第2关仍锁定', a.cards.length === 3 && a.cards[1].locked, `ink2=${a.cards[1]?.ink}`);
  check('失败后点击第2关无法进入', !(await enterStage(page, 1)));
  await shot(page, 'select_after_defeat');

  // 3. 重试第1关 → 参谋打赢
  check('失败后可重试第1关', await enterStage(page, 0));
  let res = await playAdvisor(page, 'stage1', 0);
  check('第1关胜利（参谋策略）', res === 'win' || res === 'win-final', `result=${res} rounds=${report.rounds.stage1}`);
  await shot(page, 'stage1_victory');
  if (res !== 'win' && res !== 'win-final') { await finish(browser, 1); return; }
  const sv1 = await waitForSave(page, '"stage_01":');
  check('第1关胜利后存档含 stage_01（IDBFS 落盘）', sv1.ok, `${sv1.ms}ms ${sv1.text.slice(0, 160)}`);

  // M4-2a P1（V4）：胜利面板出现即代表落盘已确认 → 此刻立即强刷不应丢进度。
  // 与上面的 waitForSave 不同：这里不等待、不轮询，直接 reload，检验修复是否消除窗口。
  {
    const t0 = Date.now();
    const before = await readSaveText(page);
    await page.reload({ waitUntil: 'load' });
    await boot(page);
    const after = await readSaveText(page);
    const kept = after.includes('"stage_01":');
    report.timings.instantReloadMs = Date.now() - t0;
    check('胜利面板出现后立即强刷不丢进度（V4 修复）', kept && before.includes('"stage_01":'),
      `reload=${Date.now() - t0}ms before=${before.includes('"stage_01":')} after=${kept}`);
    const fa = await frame(page);
    check('瞬刷后第2关仍解锁', fa.cards.length === 3 && !fa.cards[1].locked, `ink2=${fa.cards[1]?.ink}`);
    await shot(page, 'instant_reload_kept');
  }

  // 赢一关后刷新 → 进度保留（上面已 reload 过一次，此处沿用该次结果，避免重复计时）
  await shot(page, 'after_win1_reload');
  a = await frame(page);
  check('赢第1关+刷新后第1关可挑战（已通关）', a.cards.length === 3 && !a.cards[0].locked, `ink1=${a.cards[0]?.ink}`);
  check('赢第1关+刷新后第2关解锁', a.cards.length === 3 && !a.cards[1].locked, `ink2=${a.cards[1]?.ink}`);
  check('刷新后第3关仍锁定', a.cards.length === 3 && a.cards[2].locked, `ink3=${a.cards[2]?.ink}`);

  // 4. 第2关
  check('进入第2关', await enterStage(page, 1));
  res = await playAdvisor(page, 'stage2', 1);
  check('第2关胜利', res === 'win' || res === 'win-final', `result=${res} rounds=${report.rounds.stage2}`);
  await shot(page, 'stage2_victory');
  if (res !== 'win' && res !== 'win-final') { await finish(browser, 1); return; }
  a = await frame(page);
  if (a.cards.length !== 3) check('第2关后返回选关', await backToSelect(page));
  a = await frame(page);
  check('赢第2关后第3关解锁', a.cards.length === 3 && !a.cards[2].locked, `ink3=${a.cards[2]?.ink}`);
  await shot(page, 'select_after_stage2');

  // 第3关
  check('进入第3关', await enterStage(page, 2));
  res = await playAdvisor(page, 'stage3', 2);
  check('第3关胜利', res === 'win' || res === 'win-final', `result=${res} rounds=${report.rounds.stage3}`);
  await shot(page, 'stage3_victory');
  if (res !== 'win' && res !== 'win-final') { await finish(browser, 1); return; }
  const sv3 = await waitForSave(page, '"stage_03":');
  check('第3关胜利后存档含 stage_03（IDBFS 落盘）', sv3.ok, `${sv3.ms}ms ${sv3.text.slice(0, 160)}`);
  check('第3关后返回选关', await backToSelect(page));
  await shot(page, 'all_clear_select');

  // 最终刷新 → 3/3 + IndexedDB
  await page.reload({ waitUntil: 'load' });
  await boot(page);
  await shot(page, 'final_reload_3of3');
  const idb = await page.evaluate(async () => await indexedDB.databases());
  check('IndexedDB /userfs 存在', idb.some(d => d.name === '/userfs'), JSON.stringify(idb));
  const saveText = await readSaveText(page);
  report.saveContent = saveText.slice(0, 600);
  check('存档含三关通关记录', ['stage_01', 'stage_02', 'stage_03'].every(s => saveText.includes(s)), saveText.slice(0, 240));

  // 5. 分辨率矩阵
  for (const [w, h] of [[1920, 1080], [1366, 768], [1280, 720], [1024, 600], [960, 540]]) {
    await page.setViewportSize({ width: w, height: h });
    await page.waitForTimeout(900);
    const f1 = await shot(page, `select_${w}x${h}`);
    const sa = await frame(page);
    const entered = await enterStage(page, 0);
    const f2 = await shot(page, `battle_${w}x${h}`);
    const ba = await frame(page);
    const layoutOk = sa.cards.length === 3 && ba.dice.length === 6 && Object.keys(ba.grid).length === 12 && ba.ops.length === 6;
    report.matrix.push({
      w, h, enteredBattle: entered, selectCards: sa.cards.length, battleDice: ba.dice.length,
      battleCards: Object.keys(ba.grid).length, battleOps: ba.ops.length, layoutOk,
      selectShot: path.basename(f1), battleShot: path.basename(f2),
    });
    check(`分辨率 ${w}×${h} 布局完整且可进入战斗`, entered && layoutOk,
      `cards=${sa.cards.length} dice=${ba.dice.length} grid=${Object.keys(ba.grid).length} ops=${ba.ops.length}`);
    await backToSelect(page);
  }
  await page.setViewportSize({ width: 1280, height: 720 });

  check('控制台无 error', report.consoleErrors.length === 0, report.consoleErrors.join(' | '));
  check('无页面未捕获异常', report.pageErrors.length === 0, report.pageErrors.join(' | '));
  check('无失败请求/404', report.failedRequests.length === 0, JSON.stringify(report.failedRequests));
  await finish(browser, report.checks.every(c => c.ok) ? 0 : 1);
}

async function finish(browser, code) {
  report.finishedAt = new Date().toISOString();
  report.exitCode = code;
  fs.writeFileSync(path.join(OUT, 'report.json'), JSON.stringify(report, null, 2));
  console.log(`\nreport: ${path.join(OUT, 'report.json')}`);
  console.log(`checks: ${report.checks.filter(c => c.ok).length}/${report.checks.length} passed, exit=${code}`);
  await browser.close();
  try { fs.rmSync(TMP, { recursive: true, force: true }); } catch {}
  process.exit(code);
}

main().catch(async e => {
  console.error('FATAL', e);
  report.fatal = String(e && e.stack || e);
  fs.writeFileSync(path.join(OUT, 'report.json'), JSON.stringify(report, null, 2));
  process.exit(2);
});
