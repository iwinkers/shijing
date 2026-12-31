#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="市井"
BUNDLE="build/${APP_NAME}.app"
BIN="Shijing"

rm -rf build
mkdir -p "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"

echo "▸ 编译 Swift 源码"
swiftc -disable-sandbox -O -parse-as-library \
  -target arm64-apple-macosx15.0 \
  -o "${BUNDLE}/Contents/MacOS/${BIN}" \
  Sources/*.swift

echo "▸ 编译图标（Icon Composer 文档，含浅色/深色两套外观）"
DEV="/Applications/Xcode.app/Contents/Developer"
CAROUT="build/caricon"
rm -rf "${CAROUT}" && mkdir -p "${CAROUT}"
# 图标文档先复制到 /tmp 再编译：actool 直接读仓库里的 .icon 偶发 "Failed to create a catalog"，
# 复制一份即可绕开；真的编不出来就退回 Resources/IconCache 里缓存的资源。
ICONSTAGE="/tmp/shijing-iconstage"
rm -rf "$ICONSTAGE" && mkdir -p "$ICONSTAGE"
ditto "$(pwd)/AppIcon.icon" "$ICONSTAGE/AppIcon.icon"
ICON_OK=0
if "$DEV/usr/bin/actool" "$ICONSTAGE/AppIcon.icon" --compile "$(pwd)/${CAROUT}" \
  --output-format human-readable-text --notices --warnings --errors \
  --output-partial-info-plist "$(pwd)/${CAROUT}/p.plist" \
  --app-icon AppIcon --include-all-app-icons \
  --enable-on-demand-resources NO --development-region zh \
  --target-device mac --minimum-deployment-target 26.0 --platform macosx && \
   [ -f "${CAROUT}/Assets.car" ]; then
  ICON_OK=1
fi
if [ "$ICON_OK" -eq 0 ]; then
  echo "  ⚠︎ actool 没编出图标，改用 Resources/IconCache 里的缓存资源"
  cp Resources/IconCache/Assets.car "${CAROUT}/Assets.car"
  cp Resources/IconCache/AppIcon.icns "${CAROUT}/AppIcon.icns"
fi

echo "▸ 复制资源"
cp Resources/seed.json "${BUNDLE}/Contents/Resources/seed.json"
mkdir -p "${BUNDLE}/Contents/Resources/data"
cp Resources/data/data.json "${BUNDLE}/Contents/Resources/data/data.json"
cp Resources/AppIconLight.png "${BUNDLE}/Contents/Resources/AppIconLight.png"
cp Resources/AppIconDark.png "${BUNDLE}/Contents/Resources/AppIconDark.png"
cp "${CAROUT}/Assets.car" "${BUNDLE}/Contents/Resources/Assets.car"
cp "${CAROUT}/AppIcon.icns" "${BUNDLE}/Contents/Resources/AppIcon.icns"
cp Info.plist "${BUNDLE}/Contents/Info.plist"

echo "▸ 生成 PkgInfo"
printf 'APPL????' > "${BUNDLE}/Contents/PkgInfo"

echo "▸ 编译桌面小组件扩展（ShijingWidget.appex）"
APPEX="${BUNDLE}/Contents/PlugIns/ShijingWidget.appex"
mkdir -p "${APPEX}/Contents/MacOS"
# -parse-as-library + 链接入口 _NSExtensionMain：扩展进程由 ExtensionFoundation 引导，
# 不能让 Swift 生成普通 main，否则启动即 SIGTRAP
swiftc -disable-sandbox -O -parse-as-library \
  -target arm64-apple-macosx15.0 \
  -framework WidgetKit -framework SwiftUI -framework AppKit -framework Foundation \
  -Xlinker -e -Xlinker _NSExtensionMain \
  Sources/WidgetShared.swift Widget/ShijingWidget.swift \
  -o "${APPEX}/Contents/MacOS/ShijingWidget"
cp Widget/Info.plist "${APPEX}/Contents/Info.plist"
# 扩展与主 App 的版本号必须一致，否则 chronod 报 bundle version did not match、桌面空卡
PB=/usr/libexec/PlistBuddy
APP_VER=$("$PB" -c "Print :CFBundleShortVersionString" "${BUNDLE}/Contents/Info.plist")
APP_BUILD=$("$PB" -c "Print :CFBundleVersion" "${BUNDLE}/Contents/Info.plist")
"$PB" -c "Set :CFBundleShortVersionString ${APP_VER}" "${APPEX}/Contents/Info.plist"
"$PB" -c "Set :CFBundleVersion ${APP_BUILD}" "${APPEX}/Contents/Info.plist"

echo "▸ 签名（先 appex 后主 App；有开发证书就用证书，小组件沙盒例外才稳）"
SIGN_ID=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/{print $2; exit}')
if [ -n "${SIGN_ID}" ]; then
  codesign --force --sign "${SIGN_ID}" --entitlements Widget/Widget.entitlements "${APPEX}"
  codesign --force --sign "${SIGN_ID}" "${BUNDLE}"
else
  codesign --force --sign - --entitlements Widget/Widget.entitlements "${APPEX}"
  codesign --force --sign - "${BUNDLE}"
fi

echo "▸ 校验"
codesign --verify --deep --strict "${BUNDLE}" && echo "签名 OK"
/usr/bin/plutil -lint "${BUNDLE}/Contents/Info.plist"
du -sh "${BUNDLE}"
echo "构建完成：${BUNDLE}"
