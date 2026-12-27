#!/bin/zsh
# Holt eine feste Version von libwebp und kopiert den Encoder unverändert nach Sources/CWebP/libwebp.
# Nur für ein Update nötig: Der Quellcode liegt im Repo, zum Bauen und Testen braucht niemand dieses Skript.
# Für eine neue Version VERSION und SHA256 anpassen, danach THIRD_PARTY_NOTICES.md und den Versionstest nachziehen.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="1.6.0"
SHA256="e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
ARCHIVE="$WORK/libwebp.tar.gz"
curl -fsSL -o "$ARCHIVE" "https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-$VERSION.tar.gz"
echo "$SHA256  $ARCHIVE" | shasum -a 256 -c - >/dev/null || { echo "Abbruch: Prüfsumme stimmt nicht." >&2; exit 1; }
tar -xzf "$ARCHIVE" -C "$WORK"
SOURCE="$WORK/libwebp-$VERSION"

TARGET="Sources/CWebP/libwebp"
rm -rf "$TARGET"
for folder in src/enc src/dsp src/utils src/webp sharpyuv; do
    mkdir -p "$TARGET/$folder"
    cp "$SOURCE/$folder"/*.[ch] "$TARGET/$folder/"
done
# Vom Decoder nur die Header, die der Encoder einbindet. Lesen bleibt Sache von macOS.
mkdir -p "$TARGET/src/dec"
cp "$SOURCE"/src/dec/*.h "$TARGET/src/dec/"
# Code für MIPS-Prozessoren, den es auf dem Mac nicht gibt.
rm -f "$TARGET"/src/dsp/*_mips*.c "$TARGET"/src/dsp/*_msa.c "$TARGET"/src/dsp/msa_macro.h

mkdir -p THIRD_PARTY_LICENSES
cp "$SOURCE/COPYING" THIRD_PARTY_LICENSES/libwebp-COPYING.txt
cp "$SOURCE/PATENTS" THIRD_PARTY_LICENSES/libwebp-PATENTS.txt

echo "Fertig: $TARGET (libwebp $VERSION)"
