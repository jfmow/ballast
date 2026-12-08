#!/bin/zsh
# ./build.sh           build dist/Ballast.app
# ./build.sh run       build and open it
# ./build.sh install   build, copy to /Applications and open it
# ./build.sh dmg       build a signed DMG for Apple silicon and Intel, for testing
# ./build.sh release   the same, notarized by Apple and ready to share
set -e
cd "${0:A:h}"
command=$1
id=dev.suddsy.ballast
app=dist/Ballast.app
# The login saved with: xcrun notarytool store-credentials ballast --team-id 2A422A733W
profile=ballast

case "$command" in ""|run|install|dmg|release) ;; *) echo "Unknown command: $command"; exit 1 ;; esac

# Signing with the same identity every time keeps Full Disk Access working after a rebuild. Ad-hoc signing loses it.
identities=$(security find-identity -v -p codesigning)
identity=$(awk '/Developer ID Application/ {print $2; exit}' <<< "$identities")
sharing=false
if [[ $command == dmg || $command == release ]]; then
  sharing=true
  [[ -n $identity ]] || { echo "Sharing needs a Developer ID Application certificate in your keychain."; exit 1; }
fi
if [[ $command == release ]]; then
  xcrun notarytool history --keychain-profile $profile > /dev/null 2>&1 ||
    { echo "No working notarization login. Run: xcrun notarytool store-credentials $profile --team-id 2A422A733W"; exit 1; }
fi
[[ -n $identity ]] || identity=$(awk '/Apple Development/ {print $2; exit}' <<< "$identities")

flags=(-c release --product Ballast)
$sharing && flags+=(--arch arm64 --arch x86_64)
swift build $flags
binary="$(swift build $flags --show-bin-path)/Ballast"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
cp AppIcon.icns "$app/Contents/Resources/"
signing=(--force --options runtime --entitlements Ballast.entitlements --sign "${identity:--}")
$sharing && signing+=(--timestamp)
codesign $signing "$app"
codesign --verify --strict "$app"

quit() { osascript -e "if application id \"$id\" is running then tell application id \"$id\" to quit" 2> /dev/null || true; sleep 1; }

# Uploads a file and waits for Apple's answer. notarytool can exit normally even when the answer is no.
notarize() {
  local answer
  answer=$(xcrun notarytool submit "$1" --keychain-profile $profile --wait 2>&1) || { echo "$answer"; exit 1; }
  echo "$answer"
  grep -q "status: Accepted" <<< "$answer" || { echo "Apple didn't accept $1. See: xcrun notarytool log <id> --keychain-profile $profile"; exit 1; }
}

case "$command" in
  run) quit; open "$app" ;;
  install) quit; rm -rf /Applications/Ballast.app; cp -R "$app" /Applications/; open /Applications/Ballast.app ;;
  dmg|release)
    version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
    dmg=dist/Ballast-$version.dmg
    if [[ $command == release ]]; then
      ditto -c -k --keepParent "$app" dist/Ballast.zip
      notarize dist/Ballast.zip
      rm dist/Ballast.zip
      # Attaches Apple's approval, so the app opens even on a Mac that's offline.
      xcrun stapler staple "$app"
    fi
    rm -rf dist/dmg "$dmg"
    mkdir dist/dmg
    ditto "$app" dist/dmg/Ballast.app
    ln -s /Applications dist/dmg/Applications
    hdiutil create -quiet -volname Ballast -srcfolder dist/dmg -format UDZO "$dmg"
    rm -rf dist/dmg
    codesign --sign "$identity" --timestamp "$dmg"
    if [[ $command == release ]]; then
      notarize "$dmg"
      xcrun stapler staple "$dmg"
      spctl --assess --type open --context context:primary-signature --verbose "$dmg"
    fi
    echo "Made $dmg" ;;
esac
