#!/usr/bin/env python3
"""
Antigravity CLI (agy) statusLine 额度同步桥接脚本
配置在 ~/.gemini/antigravity-cli/settings.json 的 statusLine.command 中：
  - 读取 CLI 传入 stdin 的实时状态 JSON（包含 quota / rate_limits / context_window 等）
  - 原子同步写入 ~/.antigravity-menubar/quota.json 供 macOS 状态栏应用展示
  - 向 stdout 输出简洁终端状态行，保持 CLI 正常体验
"""

from __future__ import annotations

import datetime
import json
import os
import sys
from pathlib import Path

STATE_DIR = Path.home() / ".antigravity-menubar"
QUOTA_FILE = STATE_DIR / "quota.json"


def utc_now_iso() -> str:
    return (
        datetime.datetime.now(datetime.timezone.utc)
        .isoformat(timespec="milliseconds")
        .replace("+00:00", "Z")
    )


def save_quota_payload(payload: dict) -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    enriched = dict(payload)
    enriched.setdefault("updatedAt", utc_now_iso())
    tmp_file = STATE_DIR / f"quota.json.tmp.{os.getpid()}"
    with tmp_file.open("w", encoding="utf-8") as f:
        json.dump(enriched, f, ensure_ascii=False, indent=2)
    os.replace(tmp_file, QUOTA_FILE)


def main() -> None:
    model_name = "Antigravity"
    ctx_text = ""
    try:
        raw = sys.stdin.read()
        if raw.strip():
            data = json.loads(raw)
            if isinstance(data, dict):
                save_quota_payload(data)
                model_obj = data.get("model")
                if isinstance(model_obj, dict):
                    model_name = model_obj.get("display_name") or model_obj.get("name") or model_name
                elif isinstance(model_obj, str):
                    model_name = model_obj
                ctx = data.get("context_window") or {}
                if isinstance(ctx, dict) and ctx.get("used_percentage") is not None:
                    ctx_text = f" · Context {int(round(float(ctx['used_percentage'])))}%"
    except Exception:
        pass

    sys.stdout.write(f"✦ {model_name}{ctx_text}\n")
    sys.stdout.flush()


if __name__ == "__main__":
    main()
