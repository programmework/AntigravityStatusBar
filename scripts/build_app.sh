#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AntigravityStatusBar"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ICON_PNG="${ROOT_DIR}/Assets/AppIcon-1024.png"
XCASSETS_DIR="${ROOT_DIR}/Assets/Assets.xcassets"
APPICONSET_DIR="${XCASSETS_DIR}/AppIcon.appiconset"

echo "==> 正在编译 Release 版本..."
cd "${ROOT_DIR}"
swift build -c release "$@"

BIN_PATH="$(swift build -c release "$@" --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "错误：未找到编译产物 ${BIN_PATH}" >&2
    exit 1
fi

echo "==> 正在组装 macOS 应用包 ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

# 生成全尺寸 PNG 并用 Xcode 官方 actool 编译标准 Assets.car + AppIcon.icns
if [[ -f "${ICON_PNG}" ]]; then
    echo "==> 正在通过 Xcode actool 编译标准 macOS AppIcon..."
    sips -s format png -z 16 16     "${ICON_PNG}" --out "${APPICONSET_DIR}/icon_16x16.png"      >/dev/null
    sips -s format png -z 32 32     "${ICON_PNG}" --out "${APPICONSET_DIR}/icon_16x16@2x.png"   >/dev/null
    sips -s format png -z 32 32     "${ICON_PNG}" --out "${APPICONSET_DIR}/icon_32x32.png"      >/dev/null
    sips -s format png -z 64 64     "${ICON_PNG}" --out "${APPICONSET_DIR}/icon_32x32@2x.png"   >/dev/null
    sips -s format png -z 128 128   "${ICON_PNG}" --out "${APPICONSET_DIR}/icon_128x128.png"    >/dev/null
    sips -s format png -z 256 256   "${ICON_PNG}" --out "${APPICONSET_DIR}/icon_128x128@2x.png" >/dev/null
    sips -s format png -z 256 256   "${ICON_PNG}" --out "${APPICONSET_DIR}/icon_256x256.png"    >/dev/null
    sips -s format png -z 512 512   "${ICON_PNG}" --out "${APPICONSET_DIR}/icon_256x256@2x.png" >/dev/null
    sips -s format png -z 512 512   "${ICON_PNG}" --out "${APPICONSET_DIR}/icon_512x512.png"    >/dev/null
    cp "${ICON_PNG}" "${APPICONSET_DIR}/icon_512x512@2x.png"

    xcrun actool "${XCASSETS_DIR}" \
        --compile "${RESOURCES_DIR}" \
        --platform macosx \
        --minimum-deployment-target 14.0 \
        --app-icon AppIcon \
        --output-partial-info-plist "${DIST_DIR}/assetcatalog_generated_info.plist" \
        >/dev/null
    rm -f "${DIST_DIR}/assetcatalog_generated_info.plist"
fi

cat > "${CONTENTS_DIR}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>AntigravityStatusBar</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.antigravity.statusbar</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>AntigravityStatusBar</string>
    <key>CFBundleDisplayName</key>
    <string>Antigravity 状态栏</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.1</string>
    <key>CFBundleVersion</key>
    <string>4</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> 正在执行本地签名并刷新 macOS LaunchServices 图标注册..."
codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true
touch "${APP_BUNDLE}"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "${APP_BUNDLE}" >/dev/null 2>&1 || true

echo "==> 完成！启动命令："
echo "    open \"${APP_BUNDLE}\""
