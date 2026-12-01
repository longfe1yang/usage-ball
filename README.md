# 用量提示球（UsageBall）

一个原生 macOS 悬浮球应用（Swift 6 + SwiftUI + AppKit），以经典的「360 流量球」式透明玻璃水球界面，**自动跟随当前前台应用**，实时展示 **ChatGPT / Codex** 或 **Antigravity** 的剩余额度与重置倒计时。

- **当前版本**：`v1.3.3`（Build `15`）
- **运行环境**：macOS 13 Ventura 及以上（支持 Apple Silicon `arm64` + Intel `x86_64` 通用二进制）
- **版本记录**：详见 [CHANGELOG.md](./CHANGELOG.md)

---

## 核心特性

### 1. 单球双源，前台自动跟随
- **无感切换**：ChatGPT / Codex 在前台时显示 `GPT`；Antigravity 在前台时自动切换显示 `AG`。
- **切后台省资源**：切换到其他应用时保留上次额度并暂停轮询（球体右上角显示暂停标记）；点击球体或详情面板**不会抢占焦点**，也不会改变当前来源。
- **独立缓存与防竞态**：两家额度在本地分别持久化缓存，并基于请求代次（generation）拦截过期响应，快速切换应用时旧请求绝不会覆盖新来源。

### 2. 双窗口水位球 + 详情面板
- **直观水球视觉**：72×72 无材质底板、窗口背景完全透明；水位随剩余百分比升降，带波浪、折射、高光与气泡效果，遵循系统「减少动态效果」设置。
- **5 小时 + 7 天同屏展示**：球内主数字与水位优先显示 **5 小时窗口剩余**，外圈进度环与底部胶囊小字显示 **7 天（每周）窗口剩余**；任一关键窗口低于 20% 时自动切为红色警戒配色。
- **三套多色渐变皮肤**：内置 **绿色、蓝色、紫色** 三套球体皮肤，可在详情面板设置中即时切换。
- **中文化详情视图**：列出所有额度分组、已用占比、剩余百分比与动态重置倒计时；Antigravity 的分组与窗口在展示层自动中文化（已有离线缓存也会同步显示中文）。
- **macOS 原生桌面体验**：跨 Spaces 显示、全屏辅助显示、拖拽后自动边缘吸附并记住位置，支持 `SMAppService` 登录时自动启动。

### 3. 安全 Reset（ChatGPT / Codex 专属）
- 详情页展示可用 Reset 次数与最近到期时间。
- 执行 Reset 前必须**二次确认**；每次操作生成 UUID 幂等键，网络失败后重试会复用同一键，避免重复消耗额度。
- Antigravity 模式下不展示 GPT 专属 Reset 操作。

---

## 双来源适配一览

| 维度 | ChatGPT / Codex (`GPT`) | Antigravity (`AG`) |
|---|---|---|
| 前台应用识别 | `com.openai.chat` / `com.openai.codex` | `com.google.antigravity` |
| 本地通信方式 | 启动本机自带 `codex app-server --stdio`（JSON-RPC） | 读取 `~/.gemini/antigravity/daemon/hub_*.json`，直连 `127.0.0.1` |
| 调用接口 | `account/rateLimits/read`<br>`account/rateLimitResetCredit/consume` | 依次兼容：`RetrieveUserQuotaSummary`、`GetUserStatus`、`GetCommandModelConfigs` |
| 额度展示 | 主/次窗口及动态模型限额（5 小时 / 7 天等） | 仅展示 Gemini 模型额度及各周期窗口（过滤 Claude / GPT，中文化展示） |
| Reset 能力 | 支持（二次确认 + 幂等键） | 不适用（隐藏入口） |
| 离线缓存键 | `usageSnapshot.v1` | `usageSnapshot.antigravity.v1` |

---

## 隐私与安全设计

- **不碰登录凭据**：不直接读取 `~/.codex/auth.json`，不读取 Google OAuth Token，也不保存任何账号密码或登录令牌。
- **纯本机通信**：不连接任何第三方服务器。
  - ChatGPT / Codex 仅通过标准输入输出与本机 `codex app-server` 通信。
  - Antigravity 在读取 daemon 发现文件前校验文件大小与进程存活（`kill(pid, 0)`），凭据仅驻留内存、请求固定发往 `127.0.0.1`，且禁用代理、Cookie、缓存与 HTTP 重定向。
- **如实展示数据**：仅展示服务实际返回的剩余百分比及恢复时间；缺失的额度不会伪装成 `100%`，积分余额也不会被强行换算为百分比。
- **本地存储范围**：仅通过 `UserDefaults` 保存两家最后一次用量快照、悬浮球位置、皮肤、当前来源与登录启动状态。

---

## 前置条件与使用方式

### 前置条件
- **系统**：macOS 13 Ventura 或更高版本。
- **GPT 用量**：已安装并登录 ChatGPT / Codex 桌面应用，或已安装并登录 Codex CLI（优先查找应用包内自带的 `codex`，找不到时回退到 Homebrew / `/usr/local/bin` / `~/.local/bin` / `PATH`）。
- **AG 用量**：已安装并登录 Antigravity 且本机服务已启动（当前适配 Antigravity `2.34.0` 的 `hub_*.json` daemon 连接格式）。

### 交互说明
- **左键单击悬浮球**：打开或收起用量详情面板（不抢当前应用焦点）。
- **左键拖拽悬浮球**：自由移动位置，松手后自动吸附到屏幕左/右边缘并持久化位置。
- **右键悬浮球**：快捷菜单（查看详情、立即刷新、开关登录时启动、退出应用）。
- **自动刷新**：仅在对应应用处于前台时每 2 分钟自动刷新一次，从睡眠唤醒后也会重新检测前台应用。

---

## 项目结构

```text
.
├── Package.swift                             # SwiftPM 配置（Swift 6 / macOS 13+）
├── Resources/
│   └── Info.plist                            # 应用元数据与版本号（LSUIElement 无 Dock 图标）
├── Sources/UsageBall/
│   ├── UsageBallMain.swift                   # 应用入口、Accessory 模式与前台/唤醒监听
│   ├── Models.swift                          # 领域模型、皮肤配色、严重度分级、中文化与倒计时格式
│   ├── UsageStore.swift                      # 核心状态管理、双源缓存隔离、防竞态轮询与安全 Reset
│   ├── CodexAppServerClient.swift            # Codex 可执行文件定位与 stdio JSON-RPC 客户端
│   ├── AntigravityClient.swift               # Antigravity 本机 daemon 发现、安全请求与额度解析
│   ├── PanelController.swift                 # 透明非激活悬浮 NSPanel、拖拽吸附与详情弹窗布局
│   └── Views/
│       ├── BallView.swift                    # 透明水球、波浪动画、7 天外圈与状态角标
│       ├── DetailView.swift                  # 详情卡片列表、Reset 二次确认与设置面板
│       └── SharedViews.swift                 # 颜色扩展、macOS 26 自适应玻璃材质与状态点
├── Tests/UsageBallTests/                     # Swift Testing 自动化测试
│   ├── ModelsTests.swift                     # 模型边界、严重度、倒计时与路径定位测试
│   ├── ProtocolTests.swift                   # Codex JSON-RPC 协议解码与 Reset 结果测试
│   ├── AntigravityTests.swift                # AG 额度解析、元数据校验与双源切换竞态测试
│   ├── PanelInteractionTests.swift           # 后台暂停状态下详情窗口反复开关测试
│   └── UITransparencyTests.swift             # 悬浮球透明像素、水位边界与皮肤配色测试
└── scripts/
    ├── build-app.sh                          # 编译 arm64 + x86_64 通用二进制 .app 并 ad-hoc 签名
    ├── build-dmg.sh                          # 打包带拖拽安装界面的通用版 DMG
    ├── build-zip.sh                          # 打包包含通用版 App、源码与安装说明的 ZIP
    ├── make-icon.swift                       # 生成应用图标（.icns）
    └── make-dmg-background.swift             # 生成 DMG 安装窗口背景图
```

---

## 构建、测试与打包

### 运行测试与构建 `.app`

```sh
swift test
bash scripts/build-app.sh
```

构建产物位于 `dist/用量提示球.app`（Apple Silicon + Intel 通用版，使用 ad-hoc 签名，无需 Apple Developer 证书）。首次在其他 Mac 上打开如遇 Gatekeeper 提示，请在 Finder 中右键应用并选择「打开」。

### 打包 DMG 或 ZIP

```sh
# 生成 dist/用量提示球-1.3.3-universal.dmg（含拖拽到 Applications 的安装界面）
bash scripts/build-dmg.sh

# 生成 dist/用量提示球-1.3.3-universal.zip（含通用版 App、源码与安装说明）
bash scripts/build-zip.sh
```

### 使用 Command Line Tools 构建（无需完整 Xcode）

可通过环境变量指定工具链、SDK 与构建选项：

```sh
DEVELOPER_DIR=/Library/Developer/CommandLineTools \
USAGEBALL_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
USAGEBALL_BUILD_SYSTEM=native \
USAGEBALL_DMG_LAYOUT=0 \
bash scripts/build-dmg.sh
```

> 说明：`USAGEBALL_DMG_LAYOUT=0` 会跳过 Finder AppleScript 排版，直接生成简洁安装镜像，适合无界面或自动化构建环境。

---

## 自动化测试覆盖

内置 Swift Testing 测试套件，全部基于本地固定数据（不会消耗真实 Reset 次数），覆盖：
- 剩余百分比夹取、严重度阈值、5 小时 / 7 天窗口独立选取与倒计时格式化
- Codex JSON-RPC 协议多桶/旧版回退解析、错误透传及全部 Reset 返回态
- Antigravity 分组/模型级额度解析、snake_case 兼容、进程元数据校验与空数据防误判
- 双来源独立缓存、快速切换下的过期响应拦截、后台暂停与重启恢复
- 后台暂停状态下详情弹窗反复打开关闭交互
- 悬浮球窗口四角与背景像素完全透明校验及水位空/满状态渲染
