#!/usr/bin/env python3
"""M3 Web 发布候选版导出脚本（测试门禁 → Web Release 导出 → 清单 → zip）。

用法（项目根目录）：
    python scripts/export_web.py [--godot <godot可执行文件路径>]

流程：
  1. 依次运行全部 headless 测试；任一测试退出码非 0 立即中止（不导出）。
  2. 全部通过后执行 --export-release "Web" build/web/index.html。
  3. 打印 build/web 输出文件清单与大小。
  4. 打包 build/web.zip（zip 根即站点根，index.html 位于 zip 根部）。

退出码：0 成功；1 测试失败/导出失败/产物缺失。
"""

import argparse
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_GODOT = "D:/Godot/Godot_v4.7.2-stable_win64.exe"
PRESET_NAME = "Web"
EXPORT_DIR = PROJECT_ROOT / "build" / "web"
EXPORT_ENTRY = EXPORT_DIR / "index.html"
ZIP_PATH = PROJECT_ROOT / "build" / "web.zip"

# 全部既有 headless 测试（tests/scripted_rng.gd 为共享工具，非测试入口；
# ui_autoplay / ui_progress_play / ui_restart_check 为带渲染的 UI 自动操作脚本，另行运行）。
TESTS = [
    "smoke_test.gd",
    "test_battle_rules.gd",
    "test_attributes.gd",
    "test_data_repository.gd",
    "test_data_validation.gd",
    "test_battle_service.gd",
    "test_ai_legal.gd",
    "test_simulation.gd",
    "test_view_model.gd",
    "test_save_service.gd",
    "test_stage_select.gd",
    "test_ui_layout.gd",
    "test_shields.gd",
]

RESULT_RE = re.compile(r"[Rr]esults:\s*(\d+)\s*passed,\s*(\d+)\s*failed")


def run(cmd: list[str]) -> tuple[int, str]:
    proc = subprocess.run(
        cmd,
        cwd=PROJECT_ROOT,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    return proc.returncode, proc.stdout


def human(n: int) -> str:
    return f"{n:,} B ({n / 1024 / 1024:.2f} MB)"


def main() -> int:
    parser = argparse.ArgumentParser(description="Web release export with test gate")
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", DEFAULT_GODOT))
    args = parser.parse_args()
    godot = args.godot
    if not Path(godot).exists():
        print(f"[ABORT] Godot 可执行文件不存在: {godot}")
        return 1

    print("=" * 72)
    print("阶段 1/4：全量 headless 测试门禁（任一失败立即中止）")
    print("=" * 72)
    total_passed = 0
    for name in TESTS:
        script = f"res://tests/{name}"
        code, out = run([godot, "--headless", "--path", ".", "--script", script])
        m = RESULT_RE.search(out)
        summary = f"{m.group(1)} passed, {m.group(2)} failed" if m else "(无 Results 行)"
        print(f"  {name:<28} exit={code}  {summary}")
        if code != 0:
            print(f"[ABORT] 测试失败：{name}（退出码 {code}），停止导出。完整输出：")
            print(out)
            return 1
        if m:
            total_passed += int(m.group(1))
    print(f"测试门禁通过：{len(TESTS)} 个测试脚本全部退出码 0，共 {total_passed} 项断言通过。")

    print("=" * 72)
    print("阶段 2/4：Web Release 导出")
    print("=" * 72)
    EXPORT_DIR.mkdir(parents=True, exist_ok=True)
    code, out = run(
        [godot, "--headless", "--path", ".", "--export-release", PRESET_NAME,
         "build/web/index.html"]
    )
    print(out.strip())
    if code != 0:
        print(f"[ABORT] 导出失败，退出码 {code}")
        return 1
    if not EXPORT_ENTRY.exists():
        print(f"[ABORT] 导出退出码 0 但入口文件缺失: {EXPORT_ENTRY}")
        return 1
    print(f"导出成功：{EXPORT_ENTRY}")

    print("=" * 72)
    print("阶段 3/4：输出文件清单与大小")
    print("=" * 72)
    files = sorted(p for p in EXPORT_DIR.rglob("*") if p.is_file())
    total = 0
    for p in files:
        size = p.stat().st_size
        total += size
        print(f"  {p.relative_to(EXPORT_DIR).as_posix():<24} {human(size)}")
    print(f"  合计 {len(files)} 个文件，{human(total)}")

    print("=" * 72)
    print("阶段 4/4：打包 build/web.zip")
    print("=" * 72)
    if ZIP_PATH.exists():
        ZIP_PATH.unlink()
    with zipfile.ZipFile(ZIP_PATH, "w", zipfile.ZIP_DEFLATED) as zf:
        for p in files:
            zf.write(p, p.relative_to(EXPORT_DIR).as_posix())
    print(f"  {ZIP_PATH.relative_to(PROJECT_ROOT).as_posix():<24} {human(ZIP_PATH.stat().st_size)}")
    print("完成：测试门禁 + Web 导出 + 清单 + zip 全部成功。")
    return 0


if __name__ == "__main__":
    if sys.platform == "win32":
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main())
