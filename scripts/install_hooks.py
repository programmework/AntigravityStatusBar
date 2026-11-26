#!/usr/bin/env python3
"""
安全安装/卸载 Antigravity 全局 Lifecycle Hook（~/.gemini/config/hooks.json）。
- 会将脚本复制到稳定的 ~/.antigravity-menubar/scripts/ 目录，避免移动项目后路径失效
- 安全合并 ~/.gemini/config/hooks.json，保留用户原有的其他 Hook 配置
- 刻意不注册 PreToolUse，绝不干扰用户原有的命令/文件权限审批策略
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import stat
from pathlib import Path

HOOK_KEY = "antigravity-statusbar"
GEMINI_HOOKS_FILE = Path.home() / ".gemini" / "config" / "hooks.json"
INSTALL_SCRIPTS_DIR = Path.home() / ".antigravity-menubar" / "scripts"
PROJECT_SCRIPTS_DIR = Path(__file__).resolve().parent


def install() -> None:
    INSTALL_SCRIPTS_DIR.mkdir(parents=True, exist_ok=True)

    for script_name in ("hook_reporter.py", "statusline_bridge.py"):
        src = PROJECT_SCRIPTS_DIR / script_name
        dst = INSTALL_SCRIPTS_DIR / script_name
        shutil.copy2(src, dst)
        dst.chmod(dst.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

    reporter_cmd = f"/usr/bin/python3 {INSTALL_SCRIPTS_DIR / 'hook_reporter.py'}"
    handler = {"type": "command", "command": reporter_cmd, "timeout": 5}

    hook_entry = {
        "enabled": True,
        "SessionStart": [handler],
        "PreInvocation": [handler],
        "PostToolUse": [
            {
                "matcher": "*",
                "hooks": [handler],
            }
        ],
        "PostInvocation": [handler],
        "Stop": [handler],
    }

    GEMINI_HOOKS_FILE.parent.mkdir(parents=True, exist_ok=True)
    existing: dict = {}
    if GEMINI_HOOKS_FILE.exists():
        with GEMINI_HOOKS_FILE.open("r", encoding="utf-8") as f:
            loaded = json.load(f)
            if isinstance(loaded, dict):
                existing = loaded

    existing[HOOK_KEY] = hook_entry

    tmp = GEMINI_HOOKS_FILE.with_suffix(".json.tmp")
    with tmp.open("w", encoding="utf-8") as f:
        json.dump(existing, f, ensure_ascii=False, indent=2)
        f.write("\n")
    os.replace(tmp, GEMINI_HOOKS_FILE)

    print(f"[OK] 已部署采集脚本至: {INSTALL_SCRIPTS_DIR}")
    print(f"[OK] 已写入全局 Hook 配置: {GEMINI_HOOKS_FILE}")
    print("     已注册事件: SessionStart, PreInvocation, PostToolUse(*), PostInvocation, Stop")
    refresh_existing_task_titles()


def refresh_existing_task_titles() -> None:
    """升级脚本后，立刻用禁用代理的官方 GetConversation 刷新已有 tasks.json 中的旧发言标题并过滤子 Agent"""
    tasks_file = Path.home() / ".antigravity-menubar" / "tasks.json"
    if not tasks_file.exists():
        return
    try:
        import sys
        sys.path.insert(0, str(INSTALL_SCRIPTS_DIR))
        import hook_reporter  # type: ignore

        with tasks_file.open("r", encoding="utf-8") as f:
            store = json.load(f)
        tasks = store.get("tasks")
        if not isinstance(tasks, dict):
            return

        cleaned = {}
        for conv_id, rec in tasks.items():
            if not isinstance(rec, dict):
                continue
            if rec.get("isSimulated"):
                cleaned[conv_id] = rec
                continue
            official_title, is_child = hook_reporter.fetch_official_conversation_info(conv_id)
            if is_child:
                continue
            if official_title:
                rec["title"] = official_title
                rec["titleSource"] = "official"
            else:
                rec["title"] = hook_reporter.fallback_session_title(
                    rec.get("transcriptPath"),
                    rec.get("workspacePath"),
                    conv_id,
                )
                rec["titleSource"] = "fallback"
            cleaned[conv_id] = rec

        store["tasks"] = cleaned
        tmp = tasks_file.with_suffix(".json.tmp")
        with tmp.open("w", encoding="utf-8") as f:
            json.dump(store, f, ensure_ascii=False, indent=2)
        os.replace(tmp, tasks_file)
        print(f"[OK] 已刷新现有 {len(cleaned)} 个会话为简洁会话名")
    except Exception as exc:
        print(f"[WARN] 刷新现有会话名跳过: {exc}")


def uninstall() -> None:
    if not GEMINI_HOOKS_FILE.exists():
        print("[INFO] 未找到 hooks.json，无需卸载。")
        return

    with GEMINI_HOOKS_FILE.open("r", encoding="utf-8") as f:
        existing = json.load(f)

    if isinstance(existing, dict) and HOOK_KEY in existing:
        del existing[HOOK_KEY]
        tmp = GEMINI_HOOKS_FILE.with_suffix(".json.tmp")
        with tmp.open("w", encoding="utf-8") as f:
            json.dump(existing, f, ensure_ascii=False, indent=2)
            f.write("\n")
        os.replace(tmp, GEMINI_HOOKS_FILE)
        print(f"[OK] 已从 {GEMINI_HOOKS_FILE} 移除 {HOOK_KEY}")
    else:
        print(f"[INFO] {GEMINI_HOOKS_FILE} 中未包含 {HOOK_KEY}")


def main() -> None:
    parser = argparse.ArgumentParser(description="安装或卸载 Antigravity 状态栏采集 Hook")
    parser.add_argument("--uninstall", action="store_true", help="卸载全局 Hook 配置")
    args = parser.parse_args()
    if args.uninstall:
        uninstall()
    else:
        install()


if __name__ == "__main__":
    main()
