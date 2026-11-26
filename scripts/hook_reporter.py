#!/usr/bin/env python3
"""
Antigravity Lifecycle Hook 实时状态采集器
严格遵循官方 hooks.json Input/Output 契约与 ConversationService 文档，零外部依赖，绝不阻塞 Agent 正常执行。
将任务状态原子写入 ~/.antigravity-menubar/tasks.json 供状态栏应用读取。
"""

from __future__ import annotations

import datetime
import fcntl
import json
import os
import re
import sys
import urllib.request
from pathlib import Path
from typing import Optional, Tuple

STATE_DIR = Path.home() / ".antigravity-menubar"
TASKS_FILE = STATE_DIR / "tasks.json"
LOCK_FILE = STATE_DIR / "tasks.lock"
MAX_STORED_TASKS = 80

ERROR_TERMINATION_REASONS = {
    "ERROR": "执行过程中发生错误",
    "MAX_INVOCATIONS": "已达到最大调用轮次限制",
    "MAX_FORCED_INVOCATIONS": "已达到强制续跑次数限制",
    "MAX_TOKEN_BUDGET_EXCEEDED": "已超出 Token 预算上限",
    "TERMINAL_CUSTOM_HOOK": "被自定义 Hook 终止",
    "TERMINAL_STEP_TYPE": "遇到终止型步骤停止",
}


def utc_now_iso() -> str:
    return (
        datetime.datetime.now(datetime.timezone.utc)
        .isoformat(timespec="milliseconds")
        .replace("+00:00", "Z")
    )


def fetch_official_conversation_info(conversation_id: str) -> Tuple[Optional[str], bool]:
    """
    通过官方文档化的 ConversationService/GetConversation 获取会话名称与父会话信息。
    关键：显式使用 ProxyHandler({}) 禁用系统代理（如 127.0.0.1:7890），确保直连本机 language server！
    返回: (official_title, is_child_subagent)
    """
    ls_address = os.environ.get("ANTIGRAVITY_LS_ADDRESS", "").strip()
    csrf_token = os.environ.get("ANTIGRAVITY_CSRF_TOKEN", "").strip()
    if not ls_address or not csrf_token:
        return (None, False)

    url = f"http://{ls_address}/product.v1.ConversationService/GetConversation"
    body = json.dumps({"conversationId": conversation_id}).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=body,
        headers={
            "Content-Type": "application/json",
            "Connect-Protocol-Version": "1",
            "x-antigravity-csrf-token": csrf_token,
        },
        method="POST",
    )
    try:
        # 严禁走 HTTP_PROXY/HTTPS_PROXY 访问本机服务
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        with opener.open(req, timeout=0.6) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            conv = data.get("conversation", data) if isinstance(data, dict) else {}
            metadata = conv.get("metadata") or {}
            parent_id = str(metadata.get("parentConversationId") or "").strip()
            is_child = bool(parent_id)

            annotations = conv.get("annotations") or {}
            state = conv.get("state") or {}
            title = str(annotations.get("title") or "").strip()
            if title:
                return (title[:44] + ("…" if len(title) > 44 else ""), is_child)
            summary = str(state.get("summary") or "").strip()
            if summary:
                return (summary[:44] + ("…" if len(summary) > 44 else ""), is_child)
            return (None, is_child)
    except Exception:
        return (None, False)


def extract_first_prompt_short_topic(transcript_path: Optional[str]) -> Optional[str]:
    """
    当 GetConversation 暂不可用时，只读取 transcript 第一条初始用户请求（而非最新一轮发言），
    并提炼出简短主题，避免任务名随着每轮聊天不断变成用户最新吐槽。
    """
    if not transcript_path:
        return None
    p = Path(transcript_path)
    compact = p.parent / "transcript.jsonl"
    target = compact if compact.exists() else p
    if not target.exists():
        return None
    try:
        with target.open("r", encoding="utf-8", errors="ignore") as f:
            for _ in range(10):
                line = f.readline()
                if not line:
                    break
                if '"USER_INPUT"' not in line:
                    continue
                obj = json.loads(line)
                content = str(obj.get("content") or "")
                m = re.search(r"<USER_REQUEST>\s*(.*?)\s*</USER_REQUEST>", content, flags=re.S)
                raw = m.group(1) if m else content
                raw = re.sub(r"<ADDITIONAL_METADATA>.*?</ADDITIONAL_METADATA>", "", raw, flags=re.S)
                raw = re.sub(r"\s+", " ", raw).strip()
                if raw:
                    # 截断到第一个句号/逗号或 20 字，作为干净简洁的会话名
                    first_clause = re.split(r"[。！？\n]", raw)[0].strip()
                    clean = first_clause or raw
                    return clean[:22] + ("…" if len(clean) > 22 else "")
    except Exception:
        pass
    return None


def fallback_session_title(
    transcript_path: Optional[str], workspace_path: Optional[str], fallback_id: str
) -> str:
    if workspace_path:
        name = Path(workspace_path).name
        if name:
            return f"{name} 会话"
    first_topic = extract_first_prompt_short_topic(transcript_path)
    if first_topic:
        return first_topic
    return f"会话 {fallback_id[:8]}"


def load_store() -> dict:
    if not TASKS_FILE.exists():
        return {"version": 1, "updatedAt": utc_now_iso(), "tasks": {}}
    try:
        with TASKS_FILE.open("r", encoding="utf-8") as f:
            data = json.load(f)
            if isinstance(data, dict) and isinstance(data.get("tasks"), dict):
                return data
    except Exception:
        pass
    return {"version": 1, "updatedAt": utc_now_iso(), "tasks": {}}


def save_store(store: dict) -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    tasks = store.get("tasks", {})
    if len(tasks) > MAX_STORED_TASKS:
        active = [(k, v) for k, v in tasks.items() if v.get("status") in ("running", "blocked")]
        inactive = sorted(
            [(k, v) for k, v in tasks.items() if v.get("status") not in ("running", "blocked")],
            key=lambda kv: kv[1].get("updatedAt", ""),
            reverse=True,
        )
        store["tasks"] = dict(active + inactive[: max(20, MAX_STORED_TASKS - len(active))])

    tmp_file = STATE_DIR / f"tasks.json.tmp.{os.getpid()}"
    with tmp_file.open("w", encoding="utf-8") as f:
        json.dump(store, f, ensure_ascii=False, indent=2)
    os.replace(tmp_file, TASKS_FILE)


def update_task_state(payload: dict) -> None:
    conversation_id = str(payload.get("conversationId") or "").strip()
    if not conversation_id:
        return

    event = str(payload.get("hookEventName") or "").strip()
    workspace_paths = payload.get("workspacePaths") or []
    workspace_path = workspace_paths[0] if isinstance(workspace_paths, list) and workspace_paths else payload.get("cwd")
    model_name = payload.get("modelName")
    transcript_path = payload.get("transcriptPath")
    now = utc_now_iso()

    official_title, is_child_subagent = fetch_official_conversation_info(conversation_id)
    # 过滤内部子 Agent（如 image-generator），仅在状态栏展示用户的顶层会话
    if is_child_subagent:
        return

    STATE_DIR.mkdir(parents=True, exist_ok=True)
    with LOCK_FILE.open("w", encoding="utf-8") as lock_fp:
        fcntl.flock(lock_fp.fileno(), fcntl.LOCK_EX)
        try:
            store = load_store()
            tasks = store["tasks"]
            existing = tasks.get(conversation_id)

            if official_title:
                title = official_title
                title_source = "official"
            elif existing and existing.get("titleSource") == "official" and existing.get("title"):
                title = existing["title"]
                title_source = "official"
            else:
                # 若之前是旧版本写入的长发言，这里也强制刷新为简洁会话主题
                title = fallback_session_title(transcript_path, workspace_path, conversation_id)
                title_source = "fallback"

            record = existing or {
                "conversationId": conversation_id,
                "title": title,
                "titleSource": title_source,
                "workspacePath": workspace_path,
                "modelName": model_name,
                "transcriptPath": transcript_path,
                "lastEvent": event,
                "status": "running",
                "blockReason": None,
                "blockDetail": None,
                "currentToolName": None,
                "lastError": None,
                "terminationReason": None,
                "startedAt": now,
                "updatedAt": now,
                "isSimulated": False,
            }

            record["title"] = title
            record["titleSource"] = title_source
            if workspace_path:
                record["workspacePath"] = workspace_path
            if model_name:
                record["modelName"] = model_name
            if transcript_path:
                record["transcriptPath"] = transcript_path
            record["lastEvent"] = event
            record["updatedAt"] = now

            if event in ("SessionStart", "PreInvocation"):
                record["status"] = "running"
                record["blockReason"] = None
                record["blockDetail"] = None
                record["terminationReason"] = None
                if event == "SessionStart":
                    record["startedAt"] = now
                    record["currentToolName"] = None
                    record["lastError"] = None

            elif event == "PostToolUse":
                tool_call = payload.get("toolCall") or {}
                tool_name = tool_call.get("name")
                error_text = str(payload.get("error") or "").strip()
                if tool_name:
                    record["currentToolName"] = tool_name
                # 工具单步报错后 Agent 通常会自动重试修复，仅记录 lastError 供展开查看，不误报阻塞
                record["status"] = "running"
                record["blockReason"] = None
                record["blockDetail"] = None
                record["lastError"] = error_text[:280] if error_text else None

            elif event == "PostInvocation":
                if record.get("status") != "blocked":
                    record["status"] = "running"
                record["currentToolName"] = None

            elif event == "Stop":
                reason = str(payload.get("terminationReason") or "NO_TOOL_CALL").strip()
                error_text = str(payload.get("error") or "").strip()
                record["terminationReason"] = reason
                record["currentToolName"] = None

                if reason in ERROR_TERMINATION_REASONS or error_text:
                    record["status"] = "blocked"
                    record["blockReason"] = "execution_error"
                    human_reason = ERROR_TERMINATION_REASONS.get(reason, reason)
                    detail = f"{human_reason}：{error_text[:140]}" if error_text else human_reason
                    record["blockDetail"] = detail
                    if error_text:
                        record["lastError"] = error_text[:280]
                else:
                    record["status"] = "completed"
                    record["blockReason"] = None
                    record["blockDetail"] = None

            tasks[conversation_id] = record
            store["updatedAt"] = now
            save_store(store)
        finally:
            fcntl.flock(lock_fp.fileno(), fcntl.LOCK_UN)


def main() -> None:
    event_name = ""
    try:
        raw = sys.stdin.read()
        if raw.strip():
            payload = json.loads(raw)
            if isinstance(payload, dict):
                event_name = str(payload.get("hookEventName") or "")
                update_task_state(payload)
    except Exception:
        pass

    if event_name == "Stop":
        sys.stdout.write(json.dumps({"decision": "allow"}))
    else:
        sys.stdout.write("{}")
    sys.stdout.flush()


if __name__ == "__main__":
    main()
