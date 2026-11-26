<p align="center">
  <img src="Assets/AppIcon-1024.png" width="128" height="128" alt="AntigravityStatusBar Icon" />
</p>

<h1 align="center">AntigravityStatusBar</h1>

<p align="center">
  A lightweight native macOS menu bar app for real-time <strong>Google Antigravity</strong> quota tracking and traffic-light task monitoring.
</p>

<p align="center">
  <strong>English</strong> | <a href="./README_ZH.md">简体中文</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/License-MIT-blue" alt="MIT License" />
</p>

---

## Features

- **Native macOS Template Menu Bar Icon**
  - Clean monochrome transparent template icon (`isTemplate = true`) that automatically adapts to light/dark/colored wallpapers and blends seamlessly alongside native macOS menu bar apps.
  - Centered floating Antigravity **"A"** chevron surrounded by a live progress ring:
    - **Pro / Ultra plans**: Dual semi-circle arcs (**left = 5-hour remaining**, **right = weekly remaining**).
    - **Free / Google AI Plus plans**: Automatically adapts to a single full circle representing the **weekly limit**.
  - Minimalist task badge next to the icon — hidden automatically when idle (`0`).
- **Multi-Plan Support & Self-Learning Calibration**
  - Built-in presets for **Free / Plus**, **Pro**, **Ultra 5x**, and **Ultra 20x**.
  - Tracks local Antigravity `transcript.jsonl` logs to calculate real-time 5-hour & 7-day token consumption, reset countdowns, and **Gemini Models** vs. **Claude & GPT Models** breakdown.
  - One-click **Calibrate** aligns the local tracker with your in-app percentage and automatically learns your account's effective capacity slope.
  - Also supports external `~/.antigravity-menubar/quota.json` (e.g., via `agy` CLI `statusLine` bridge) or any custom shell command outputting JSON.
- **Traffic-Light Task Monitoring & Auto-Read**
  - Driven by official Antigravity **Lifecycle Hooks** (`~/.gemini/config/hooks.json`) and documented `ConversationService` (fetches real conversation titles, never blocks `PreToolUse` approval policies).
  - 🔴 **Blocked**: Deterministic detection for `ask_question`, `BypassSandbox` approval prompts, and abnormal `Stop` errors — zero false alarms during normal builds or file writes.
  - 🟡 **Running**: Active sessions with duration and expandable model/token details.
  - 🟢 **Completed (Unread)**: Recent 24-hour background completions that clear automatically once you switch back to Antigravity.
- **Left-Click Popover & Right-Click Quick Menu**
  - **Left-click**: Adaptive-height native `NSPopover` dashboard.
  - **Right-click** (or `Control + Click`): Native `NSMenu` with **Open Antigravity**, **Refresh**, **Settings**, and **Quit**.

---

## Plan Compatibility

| Antigravity Plan | Official Limit Windows | Status Bar Ring |
| :--- | :--- | :--- |
| **Free / Google AI Plus** | Weekly limit only | Full single ring (weekly) |
| **Google AI Pro** | 5-hour rolling + Weekly cap | Dual semi-rings (left 5h / right weekly) |
| **Google AI Ultra (5x / 20x)** | 5-hour rolling + High weekly cap | Dual semi-rings (left 5h / right weekly) |

---

## Quick Start

### Option 1: Download Prebuilt App (Apple Silicon)

1. Download `AntigravityStatusBar-v1.0.2-macos-arm64.zip` from [Releases](../../releases) and unzip it.
2. Move `AntigravityStatusBar.app` to `/Applications`.
3. Install the official Lifecycle Hook collector:
   ```bash
   python3 install_hooks.py
   ```
4. Launch `AntigravityStatusBar.app` (on first launch, right-click → **Open** if macOS Gatekeeper prompts for an ad-hoc signed app).

### Option 2: Build from Source

Requires **macOS 14+** and **Xcode** (Swift 6+):

```bash
git clone https://github.com/programmework/AntigravityStatusBar.git
cd AntigravityStatusBar

# 1. Run unit tests
swift test

# 2. Build Release .app bundle (compiles Assets.car & AppIcon.icns via actool)
./scripts/build_app.sh

# 3. Register global Antigravity Lifecycle Hook (safely merges into ~/.gemini/config/hooks.json)
python3 scripts/install_hooks.py

# 4. Launch
open dist/AntigravityStatusBar.app
```

To uninstall the Lifecycle Hook cleanly:
```bash
python3 scripts/install_hooks.py --uninstall
```

---

## External Quota Sources (Optional)

### 1. Antigravity CLI (`agy`) `statusLine` Bridge

Add the included bridge script to `~/.gemini/antigravity-cli/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "/usr/bin/python3 ~/.antigravity-menubar/scripts/statusline_bridge.py",
    "stack_with_default": true
  }
}
```

### 2. Custom JSON File or Shell Command

Write to `~/.antigravity-menubar/quota.json` (or configure a custom command in **Settings → Quota Source** outputting JSON to `stdout`):

```json
{
  "fiveHourRemaining": 82,
  "fiveHourResetAt": "2026-11-26T18:30:00Z",
  "weeklyRemaining": 92,
  "weeklyResetAt": "2026-12-03T15:00:00Z",
  "planTier": "Google AI Pro",
  "modelGroups": [
    { "name": "Gemini Models", "remainingPercent": 82 },
    { "name": "Claude & GPT Models", "remainingPercent": 100 }
  ]
}
```

---

## Privacy & Architecture

- **100% local & read-only**: No telemetry, no cloud sync, no credential scraping, and no probing of undocumented private services.
- Task status uses official Antigravity Lifecycle Hooks (`SessionStart`, `PreInvocation`, `PostToolUse`, `PostInvocation`, `Stop`) and documented `ConversationService/GetConversation`. `PreToolUse` is intentionally never registered so your permission prompts remain untouched.

## License

[MIT](LICENSE)
