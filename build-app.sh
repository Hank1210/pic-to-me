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
# Debug-Informationen entfernen: Sie enthalten die Pfade dieses Rechners und damit den Benutzernamen.
strip -S "$APP/Contents/MacOS/PicToMeApp"
cp Support/PicToMe-Info.plist "$APP/Contents/Info.plist"
cp Support/en.lproj/ServicesMenu.strings "$APP/Contents/Resources/en.lproj/"

# Lizenztexte der Drittkomponenten; die BSD-Lizenz verlangt sie auch in der fertigen App.
mkdir -p "$APP/Contents/Resources/Licenses"
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/Licenses/"
cp -R THIRD_PARTY_LICENSES "$APP/Contents/Resources/Licenses/"

# App-Symbol: wird aus Scripts/make-icon.swift gezeichnet, nicht als Binärdatei im Repo abgelegt.
ICONSET="build.noindex/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
swift Scripts/make-icon.swift "build.noindex/AppIcon-1024.png"
for px in 16 32 128 256 512; do
    sips -z $px $px "build.noindex/AppIcon-1024.png" --out "$ICONSET/icon_${px}x${px}.png" >/dev/null
    sips -z $((px * 2)) $((px * 2)) "build.noindex/AppIcon-1024.png" --out "$ICONSET/icon_${px}x${px}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

xattr -cr "$APP"
# Die Berechtigungen enthalten bewusst keinen Netzwerkzugriff.
codesign --force --sign - --entitlements Support/PicToMe.entitlements "$APP"

echo "Fertig: $PWD/$APP"
