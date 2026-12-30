#!/bin/zsh
# dist/ES-7000H スキャン.app を作る
set -e
cd "${0:A:h}"
swift build -c release --product ES7000HScan
APP="dist/ES-7000H スキャン.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/ES7000HScan" "$APP/Contents/MacOS/"
cp -R Resources/sane.d "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/"
codesign --force --sign - "$APP"
echo "$PWD/$APP"
