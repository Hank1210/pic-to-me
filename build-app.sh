#!/bin/zsh
# Baut „Pic to me.app“ (universal, ad hoc signiert, mit App-Sandbox) nach build/.
# build ist ein Verweis auf build.noindex: Spotlight indiziert ihn nicht, sonst erscheint jeder Build in der App-Übersicht.
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p build.noindex
[[ -L build ]] || ln -s build.noindex build

ARCHS=(--arch arm64 --arch x86_64)
swift build -c release --product PicToMeApp "${ARCHS[@]}"

APP="build/Pic to me.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
# Leere Sprachordner: macOS zeigt Menüs und Dialoge dann in der Sprache des Systems.
mkdir -p "$APP/Contents/Resources/de.lproj" "$APP/Contents/Resources/en.lproj"
cp "$(swift build -c release "${ARCHS[@]}" --show-bin-path)/PicToMeApp" "$APP/Contents/MacOS/PicToMeApp"
cp Support/PicToMe-Info.plist "$APP/Contents/Info.plist"
cp Support/en.lproj/ServicesMenu.strings "$APP/Contents/Resources/en.lproj/"
xattr -cr "$APP"
# Die Berechtigungen enthalten bewusst keinen Netzwerkzugriff.
codesign --force --sign - --entitlements Support/PicToMe.entitlements "$APP"

echo "Fertig: $PWD/$APP"
