# 更新日志（Changelog）

本文件记录「用量提示球（UsageBall）」的版本变更，格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)。

## [1.3.4] - 2026-12-04（Build 16）

### 修复与优化
- **修复 Antigravity 偶发回退到模型列表导致出现大量重复卡片的问题**：
  - `RetrieveUserQuotaSummary` 在 `forceRefresh: true` 失败时，先尝试 `forceRefresh: false` 读取本机已有 5 小时 / 每周汇总，不再立刻降级到 `GetUserStatus`。
  - 增强汇总分组与窗口时长识别（兼容 `window` / `displayName` / `bucketId` 字段及非 `Gemini` 命名的主分组）。
  - 即使极端情况下回退到 `GetUserStatus` / `GetCommandModelConfigs`（或读取旧离线缓存中的多模型列表），也会自动将同一套 Gemini 变体（如 `High` / `XHigh` / `Medium` / `Low`）聚合为 1 条简洁的「Gemini 模型 · 5 小时额度 / 当前额度」，不再刷屏展开多张重复卡片。

## [1.3.3] - 2026-12-01（Build 15）

### 变更与修复
- **Antigravity 仅展示 Gemini 模型额度**：
  - 在解析层（`AntigravityQuotaParser`）过滤掉 `Claude / GPT` 等非 Gemini 分组与模型额度，避免 Claude / GPT 消耗拉低悬浮球上的 5 小时 / 7 天剩余显示。
  - 在模型与展示层（`UsageSnapshot.visibleBuckets`、`DetailView`）同步过滤非 Gemini 条目，升级后无需手动清理旧离线缓存即可生效。
  - 详情页底部标注更新为「Antigravity · Gemini 额度」，并补充对应自动化测试用例。

## [1.3.2] - 2026-11-25（Build 14）

> 当前首个整理发布至 GitHub 仓库的完整通用版本，整合了 ChatGPT / Codex 与 Antigravity 双来源统一悬浮球能力。

### 新增
- **双来源自动切换**：单一悬浮球根据前台应用自动在 ChatGPT / Codex（`GPT`）与 Antigravity（`AG`）之间切换；切到其他应用时保留上次用量并暂停刷新，点击悬浮球或详情面板不抢焦点、不改变当前来源。
- **Antigravity 本机额度接入**：
  - 适配 Antigravity `2.34.0` 的本机 daemon 发现格式（`~/.gemini/antigravity/daemon/hub_*.json`），校验文件大小、参数合法性与进程存活（`kill(pid, 0)`）。
  - 仅通过 `127.0.0.1` 通信，禁用代理、Cookie、缓存与 HTTP 重定向；依次兼容 `RetrieveUserQuotaSummary`、`GetUserStatus`、`GetCommandModelConfigs`。
  - 展示层自动将 Antigravity 分组（Gemini 模型、Claude / GPT 模型）与周期窗口（5 小时额度、每周额度）中文化，并兼容已有离线缓存。
- **双窗口水位球与皮肤系统**：
  - 72×72 全透明玻璃水球，支持波浪、折射、高光、气泡及系统「减少动态效果」适配。
  - 主数字与水位优先展示 5 小时剩余，外圈进度环与底部胶囊小字展示 7 天（每周）剩余；临界状态（剩余 < 20%）自动切换红色警示样式。
  - 内置绿色、蓝色、紫色三套多色渐变皮肤。
- **ChatGPT / Codex 额度与安全 Reset**：
  - 自动定位 ChatGPT / Codex 应用包内或本机 CLI 的 `codex`，通过 `app-server --stdio` JSON-RPC 读取多窗口限额与 Reset 额度。
  - 支持二次确认 + UUID 幂等键的安全 Reset（失败重试复用同一键避免重复消耗）；Antigravity 来源下隐藏 Reset 卡片。
- **macOS 桌面集成与分发打包**：
  - 支持跨 Spaces、全屏辅助显示、拖拽边缘吸附与位置记忆、登录时自动启动（`SMAppService`）以及 macOS 26+ 原生 `.glassEffect` 自适应玻璃材质。
  - 提供 `build-app.sh`、`build-dmg.sh`、`build-zip.sh` 脚本，支持输出 Apple Silicon (`arm64`) + Intel (`x86_64`) 通用二进制安装包及 Command Line Tools 无界面构建。

### 稳定性与验证
- 双来源使用独立缓存键（`usageSnapshot.v1` / `usageSnapshot.antigravity.v1`）并引入 `activityGeneration` 防止快速切换时过期响应或错误覆盖新来源。
- 不伪造缺失额度为 100%，不将积分余额强行换算成百分比。
- 配套完整 Swift Testing 自动化测试，覆盖协议解码、额度解析、双源竞态防护、窗口透明度像素校验及后台暂停交互。
