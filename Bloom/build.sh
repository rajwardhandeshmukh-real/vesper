#!/bin/zsh
# Builds Vesper.app and Vesper.saver into ./build and installs the screen saver. No Xcode needed.
set -e
ROOT="${0:A:h}"
cd "$ROOT"
BUILD="${BLOOM_BUILD:-$HOME/Library/Caches/BloomBuild}"
OUT="$ROOT/build"

echo "› Compiling (release)…"
swift build -c release --scratch-path "$BUILD"
BIN="$BUILD/release"

if [[ ! -f Resources/Vesper.icns ]]; then
  echo "› Drawing the app icon from code…"
  TMP=$(mktemp -d)
  "$BIN/BloomPreview" --icon "$TMP/icon.png"
  mkdir "$TMP/Vesper.iconset"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon.png" --out "$TMP/Vesper.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$TMP/Vesper.iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$TMP/Vesper.iconset" -o Resources/Vesper.icns
fi

echo "› Packaging Vesper.app…"
rm -rf "$OUT/Vesper.app" "$OUT/Vesper.saver" "$OUT/Lyra.app" "$OUT/Lyra.saver"
mkdir -p "$OUT/Vesper.app/Contents/MacOS" "$OUT/Vesper.app/Contents/Resources"
cp "$BIN/BloomApp" "$OUT/Vesper.app/Contents/MacOS/Vesper"
cp Resources/App-Info.plist "$OUT/Vesper.app/Contents/Info.plist"
cp Resources/Vesper.icns "$OUT/Vesper.app/Contents/Resources/Vesper.icns"
codesign --force --sign - "$OUT/Vesper.app"

echo "› Packaging Vesper.saver…"
mkdir -p "$OUT/Vesper.saver/Contents/MacOS" "$OUT/Vesper.saver/Contents/Resources"
cp "$BIN/libBloomSaver.dylib" "$OUT/Vesper.saver/Contents/MacOS/Vesper"
cp Resources/Saver-Info.plist "$OUT/Vesper.saver/Contents/Info.plist"
cp Resources/Vesper.icns "$OUT/Vesper.saver/Contents/Resources/thumbnail.icns"
codesign --force --sign - "$OUT/Vesper.saver"

echo "› Installing the screen saver…"
mkdir -p "$HOME/Library/Screen Savers"
rm -rf "$HOME/Library/Screen Savers/Vesper.saver" "$HOME/Library/Screen Savers/Lyra.saver" \
       "$HOME/Library/Screen Savers/Inkbloom.saver" "$HOME/Library/Screen Savers/Bloom.saver"
cp -R "$OUT/Vesper.saver" "$HOME/Library/Screen Savers/"

echo "✓ Done: $OUT/Vesper.app"
