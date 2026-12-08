#!/bin/zsh
# Builds dist/Ballast.app. Pass "install" to copy it to /Applications, or "run" to open it.
set -e
cd "${0:A:h}"
swift build -c release --product Ballast
app=dist/Ballast.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Ballast "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
[[ -f AppIcon.icns ]] && cp AppIcon.icns "$app/Contents/Resources/"
# A real identity keeps Full Disk Access working after a rebuild. Ad-hoc signing loses it.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app"
case "$1" in
  install) rm -rf /Applications/Ballast.app; cp -R "$app" /Applications/; open /Applications/Ballast.app ;;
  run) osascript -e 'tell application id "local.ballast.app" to quit' 2>/dev/null || true; sleep 1; open "$app" ;;
esac
