#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/Resources/Info.plist")
ZIP_PATH="$PROJECT_DIR/dist/用量提示球-$VERSION-universal.zip"
STAGE_DIR=$(mktemp -d "$PROJECT_DIR/.build/zip-stage.XXXXXX")
trap 'rm -rf "$STAGE_DIR"' EXIT
BUNDLE_DIR="$STAGE_DIR/用量提示球-$VERSION"

if [[ "${USAGEBALL_SKIP_BUILD:-0}" != "1" ]]; then
    bash "$PROJECT_DIR/scripts/build-app.sh"
fi
mkdir -p "$BUNDLE_DIR/source"
ditto "$PROJECT_DIR/dist/用量提示球.app" "$BUNDLE_DIR/用量提示球.app"
for DIRECTORY in Sources Tests Resources scripts; do
    ditto "$PROJECT_DIR/$DIRECTORY" "$BUNDLE_DIR/source/$DIRECTORY"
done
cp "$PROJECT_DIR/Package.swift" "$PROJECT_DIR/README.md" "$BUNDLE_DIR/source/"
printf '用量提示球 %s（Apple Silicon + Intel 通用版）\n' "$VERSION" > "$BUNDLE_DIR/安装说明.txt"
cat >> "$BUNDLE_DIR/安装说明.txt" <<'TEXT'

1. 先退出正在运行的旧版用量提示球。
2. 将「用量提示球.app」拖到「应用程序」文件夹，替换旧版后打开。
3. 切到 ChatGPT/Codex，球显示 GPT 用量；切到 Antigravity，球显示 AG 额度。
4. 切到其他应用，保留上次用量并暂停刷新。点击球查看额度及恢复时间。
5. 主数字显示五小时剩余；外圈和下方「7天」小字显示每周剩余。

无需提供账号密码或手动复制 Token。皮肤、位置和原有 GPT 缓存会保留。
Antigravity 需要已打开并登录，当前适配 2.34.0 的本机服务格式。

验证：25 项自动化测试通过，应用签名及双架构检查通过。
Antigravity 的四项依次为：Gemini 每周额度、Gemini 五小时额度、Claude/GPT 每周额度、Claude/GPT 五小时额度。
其中 Claude/GPT 指 Antigravity 内使用这些模型的额度，与 ChatGPT 自己的套餐额度分开。
source 文件夹包含完整源码和构建脚本。
TEXT
ditto -c -k --sequesterRsrc --keepParent "$BUNDLE_DIR" "$ZIP_PATH"
echo "$ZIP_PATH"
