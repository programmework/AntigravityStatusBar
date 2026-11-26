<p align="center">
  <img src="Assets/AppIcon-1024.png" width="128" height="128" alt="AntigravityStatusBar Icon" />
</p>

<h1 align="center">AntigravityStatusBar</h1>

<p align="center">
  轻量级原生 macOS 状态栏应用，实时监控 <strong>Google Antigravity</strong> 剩余额度与红绿灯任务状态。
</p>

<p align="center">
  <a href="./README.md">English</a> | <strong>简体中文</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6.0" />
  <img src="https://img.shields.io/badge/License-MIT-blue" alt="MIT License" />
</p>

---

## 核心特性

- **Apple 原生透明单色状态栏图标**
  - 采用 macOS 原生模板图标（`isTemplate = true`），完全透明背景，自动随浅色/深色/彩色壁纸反色融合，与系统及其他菜单栏应用浑然一体。
  - 中央悬浮 Antigravity **「A」翼**，外圈为实时动态进度环：
    - **Pro / Ultra 套餐**：左右对称双半圆进度环（**左半圆 = 5 小时剩余**，**右半圆 = 一周剩余**）。
    - **Free / Google AI Plus 套餐**：自动切换为 **完整单圆环**，表示本周剩余额度。
  - 图标旁仅在任务数 > 0 时显示极简计数，空闲自动隐藏 `0`。
- **全套餐自适应 + 自学习额度校准**
  - 内置 **Free / Plus**、**Pro**、**Ultra 5x**、**Ultra 20x** 四档套餐预设。
  - 扫描本地 Antigravity `transcript.jsonl` 日志实时统计 5 小时与 7 天 Token 消耗、精准重置倒计时，并按 **Gemini Models** 与 **Claude & GPT Models** 双池展示分布。
  - 点击右上角 **「校准」** 输入客户端实际百分比，即可同步反推学习你账号的实际容量基准。
  - 同时兼容外部 `~/.antigravity-menubar/quota.json`（如 `agy` CLI `statusLine` 桥接）与自定义命令输出 JSON。
- **红绿灯任务监控与自动已读**
  - 基于 Antigravity 官方 **Lifecycle Hooks**（`~/.gemini/config/hooks.json`）与 `ConversationService` 实时采集简洁会话名与任务状态，刻意不拦截 `PreToolUse`，绝不干扰原有权限审批。
  - 🔴 **红灯（阻塞）**：基于确定性信号精准识别等待回复（`ask_question`）、沙箱外审批（`BypassSandbox`）与执行异常终止，常规写文件或编译零误报。
  - 🟡 **黄灯（执行中）**：展示会话名、实时耗时，点击卡片可展开模型、步数与 Token 拆分。
  - 🟢 **绿灯（近 24 小时未读完成）**：后台跑完亮灯提醒，切回 Antigravity 窗口后自动消掉归零，无需手动点击已读。
- **左键详卡 + 右键快捷菜单**
  - **左键单击**：弹出自适应高度的原生 `NSPopover` 监控面板。
  - **右键单击**（或 `Control + 左键`）：弹出原生 `NSMenu` 快捷菜单（打开 Antigravity / 立即刷新 / 偏好设置 / 退出）。

---

## 全套餐适配说明

| Antigravity 套餐 | 官方限额机制 | 状态栏图标形态 |
| :--- | :--- | :--- |
| **Free / Google AI Plus** | 仅一周限额 | 完整单圆环（本周剩余） |
| **Google AI Pro** | 5 小时刷新 + 一周上限 | 左右双半圆（左 5h / 右周） |
| **Google AI Ultra (5x / 20x)** | 5 小时刷新 + 5x / 20x 高上限 | 左右双半圆（左 5h / 右周） |

---

## 快速开始

### 方式一：直接下载预编译安装包（Apple Silicon）

1. 在 [Releases](../../releases) 页面下载 `AntigravityStatusBar-v1.0.1-macos-arm64.zip` 并解压。
2. 将 `AntigravityStatusBar.app` 拖入 `/Applications`（应用程序）。
3. 运行压缩包内附带脚本注册全局 Hook：
   ```bash
   python3 install_hooks.py
   ```
4. 启动应用（若首次提示未知开发者，右键点击 `.app` 选择 **打开** 即可）。

### 方式二：从源码编译构建

需要 **macOS 14+** 与 **Xcode**（Swift 6+）：

```bash
git clone https://github.com/programmework/AntigravityStatusBar.git
cd AntigravityStatusBar

# 1. 运行单元测试
swift test

# 2. 编译打包 Release .app（自动通过 Xcode actool 编译标准 Assets.car 与 AppIcon.icns）
./scripts/build_app.sh

# 3. 安装全局 Lifecycle Hook（安全合并进 ~/.gemini/config/hooks.json，不覆盖现有配置）
python3 scripts/install_hooks.py

# 4. 启动状态栏应用
open dist/AntigravityStatusBar.app
```

卸载全局 Hook：
```bash
python3 scripts/install_hooks.py --uninstall
```

---

## 外部额度数据源接入（可选）

### 1. 接入 Antigravity CLI (`agy`) 官方 `statusLine` 桥接

在 `~/.gemini/antigravity-cli/settings.json` 中添加：

```json
{
  "statusLine": {
    "type": "command",
    "command": "/usr/bin/python3 ~/.antigravity-menubar/scripts/statusline_bridge.py",
    "stack_with_default": true
  }
}
```

### 2. 本地 JSON 文件或自定义查询命令

向 `~/.antigravity-menubar/quota.json` 写入，或在 **偏好设置 → 额度数据源 → 自定义命令** 中输出如下标准 JSON：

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

## 隐私与合规

- **100% 本地运行**：无任何遥测上报、无云端服务、不读取认证凭据、不探测未文档化内部端口。
- 严格遵循 Antigravity 官方 Lifecycle Hooks 契约与 `ConversationService` 文档。

## 许可证

[MIT](LICENSE)
