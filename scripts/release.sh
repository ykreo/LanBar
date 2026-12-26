#!/bin/bash
# Собирает LanBar.app и LanBar.dmg в папку dist/. Подпись локальная (ad-hoc), без нотаризации Apple.
set -euo pipefail
cd "$(dirname "$0")/.."
rm -rf dist build
xcodebuild -project LanBar.xcodeproj -scheme LanBar -configuration Release -derivedDataPath build \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO -quiet build
mkdir -p dist/dmg
ditto build/Build/Products/Release/LanBar.app dist/dmg/LanBar.app
codesign --verify --deep --strict dist/dmg/LanBar.app
ln -s /Applications dist/dmg/Applications
hdiutil create -quiet -volname LanBar -srcfolder dist/dmg -ov -format UDZO dist/LanBar.dmg
mv dist/dmg/LanBar.app dist/ && rm -rf dist/dmg
shasum -a 256 dist/LanBar.dmg
