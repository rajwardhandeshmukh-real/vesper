#!/bin/zsh
# Builds Vesper's downloads: one Vesper.app and Vesper.saver that run on both Apple silicon and Intel
# Macs, packed as a disk image and zips in Bloom/dist, with SHA-256 checksums. No Xcode needed.
#
#   ./scripts/release.sh            build the downloads
#   ./scripts/release.sh --publish  then tag vVERSION and publish them as a GitHub release (needs gh)
#
# The version comes from Resources/App-Info.plist; the release notes from its section in CHANGELOG.md.
set -euo pipefail
ROOT="${0:A:h:h}"            # Bloom
REPO="${ROOT:h}"             # the git repository
cd "$ROOT"

PUBLISH=0
case "${1:-}" in
  "") ;;
  --publish) PUBLISH=1 ;;
  *) echo "Usage: $0 [--publish]"; exit 2 ;;
esac

plist() { /usr/libexec/PlistBuddy -c "Print $1" "$2"; }
VERSION=$(plist CFBundleShortVersionString Resources/App-Info.plist)
if [[ "$(plist CFBundleShortVersionString Resources/Saver-Info.plist)" != "$VERSION" ]]; then
  echo "✗ Resources/App-Info.plist and Saver-Info.plist have different versions"; exit 1
fi
TAG="v$VERSION"

# The release notes: this version's section of the changelog.
NOTES=$(awk -v v="$VERSION" '/^## /{ if (p) exit; if ($2 == v) { p = 1; next } } p' "$REPO/CHANGELOG.md")
if [[ -z "${NOTES//[[:space:]]/}" ]]; then
  echo "✗ CHANGELOG.md has no '## $VERSION' section"; exit 1
fi

if (( PUBLISH )); then              # check everything before spending minutes on the build
  command -v gh >/dev/null || { echo "✗ Install the GitHub CLI (gh) first"; exit 1; }
  gh auth status >/dev/null 2>&1 || { echo "✗ Sign in first: gh auth login"; exit 1; }
  [[ -z "$(git -C "$REPO" status --porcelain)" ]] || { echo "✗ Commit or stash your changes first"; exit 1; }
  # git itself may sign in as another GitHub account saved on this Mac: use gh's account for pushes.
  GIT_GH=(git -C "$REPO" -c credential.helper= -c 'credential.helper=!gh auth git-credential')
  "${GIT_GH[@]}" fetch -q origin
  [[ "$(git -C "$REPO" rev-list --count '@{u}..HEAD')" == 0 ]] || { echo "✗ Push your commits to GitHub first"; exit 1; }
  if git -C "$REPO" rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    echo "✗ $TAG already exists: raise the version in Resources/App-Info.plist and Saver-Info.plist"; exit 1
  fi
fi

BUILD="${BLOOM_BUILD:-$HOME/Library/Caches/BloomBuild}"
BUILD_X86="${BUILD}-x86_64"
DIST="$ROOT/dist"
STAGE="$DIST/stage"

echo "› Compiling for Apple silicon…"
swift build -c release --scratch-path "$BUILD"
ARM=$(swift build -c release --scratch-path "$BUILD" --show-bin-path)
echo "› Compiling for Intel…"
swift build -c release --scratch-path "$BUILD_X86" --triple x86_64-apple-macosx15.0
X86=$(swift build -c release --scratch-path "$BUILD_X86" --triple x86_64-apple-macosx15.0 --show-bin-path)

rm -rf "$DIST"
mkdir -p "$STAGE"

echo "› Packaging Vesper.app…"
APP="$STAGE/Vesper.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$ARM/BloomApp" "$X86/BloomApp" -output "$APP/Contents/MacOS/Vesper"
strip -S "$APP/Contents/MacOS/Vesper"          # no debug notes: they name folders on the Mac that built it
cp Resources/App-Info.plist "$APP/Contents/Info.plist"
cp Resources/Vesper.icns "$APP/Contents/Resources/Vesper.icns"
codesign --force --sign - "$APP"

echo "› Packaging Vesper.saver…"
SAVER="$STAGE/Vesper.saver"
mkdir -p "$SAVER/Contents/MacOS" "$SAVER/Contents/Resources"
lipo -create "$ARM/libBloomSaver.dylib" "$X86/libBloomSaver.dylib" -output "$SAVER/Contents/MacOS/Vesper"
strip -S "$SAVER/Contents/MacOS/Vesper"          # no debug notes: they name folders on the Mac that built it
cp Resources/Saver-Info.plist "$SAVER/Contents/Info.plist"
cp Resources/Vesper.icns "$SAVER/Contents/Resources/thumbnail.icns"
codesign --force --sign - "$SAVER"

echo "› Checking them…"
for b in "$APP" "$SAVER"; do
  codesign --verify --strict --deep "$b"
  archs=$(lipo -archs "$b/Contents/MacOS/Vesper")
  [[ "$archs" == *arm64* && "$archs" == *x86_64* ]] || { echo "✗ ${b:t} is only for: $archs"; exit 1; }
done

echo "› Making the disk image…"
DMG_DIR="$STAGE/dmg"
mkdir -p "$DMG_DIR"
ditto "$APP" "$DMG_DIR/Vesper.app"
ditto "$SAVER" "$DMG_DIR/Vesper.saver"
ln -s /Applications "$DMG_DIR/Applications"
cp "Resources/Read Me First.txt" "$DMG_DIR/Read Me First.txt"
DMG="$DIST/Vesper-$VERSION.dmg"
hdiutil create -quiet -volname "Vesper $VERSION" -srcfolder "$DMG_DIR" -fs HFS+ \
  -format UDZO -imagekey zlib-level=9 -ov "$DMG"
hdiutil verify -quiet "$DMG"
# The same disk image under a name that never changes, so .../releases/latest/download/Vesper.dmg
# (the website's Download button) is always the newest version.
cp "$DMG" "$DIST/Vesper.dmg"

echo "› Making the zips…"
ditto -c -k --keepParent "$APP" "$DIST/Vesper-$VERSION.zip"
ditto -c -k --keepParent "$SAVER" "$DIST/Vesper-Screen-Saver-$VERSION.zip"
FILES=("Vesper-$VERSION.dmg" "Vesper.dmg" "Vesper-$VERSION.zip" "Vesper-Screen-Saver-$VERSION.zip")
(cd "$DIST" && shasum -a 256 "${FILES[@]}" > SHA256SUMS.txt)
rm -rf "$STAGE"

# The notes shown on the release page. GitHub shows every line break in them, so lines wrapped in
# the source are joined back into their paragraph or list item (there are no code blocks to keep).
unwrap() {
  awk '
    function flush() { if (buf != "") print buf; buf = "" }
    /^[[:space:]]*$/ { flush(); print ""; next }
    /^(- |\* |#|!|\||[0-9]+\. )/ { flush(); buf = $0; next }
    { line = $0; sub(/^[[:space:]]+/, "", line); buf = (buf == "" ? line : buf " " line) }
    END { flush() }'
}
unwrap > "$DIST/notes.md" <<EOF
$NOTES

## Install

1. Download **Vesper-$VERSION.dmg** below and open it.
2. Drag **Vesper** onto **Applications**.
3. Open Vesper. The first time, macOS says it could not check Vesper for malware, because Vesper
   is a free app that is not notarized by Apple. Click **Done**, then open **System Settings ›
   Privacy & Security**, scroll down to *"Vesper" was blocked*, click **Open Anyway** and confirm.
   You only do this once.
4. When Vesper asks to control **Music**, click **OK**. Then play a song in Music.

Optional screen saver: double-click **Vesper.saver** in the disk image.

Needs macOS 15 or later, on an Apple silicon or Intel Mac. To check a download:
\`shasum -a 256 -c SHA256SUMS.txt\`
EOF

echo "✓ Built Vesper $VERSION in $DIST:"
(cd "$DIST" && ls -lh "${FILES[@]}" SHA256SUMS.txt | awk '{print "   " $5 "\t" $9}')

if (( PUBLISH )); then
  echo "› Publishing $TAG on GitHub…"
  git -C "$REPO" tag -a "$TAG" -m "Vesper $VERSION"
  "${GIT_GH[@]}" push origin "$TAG"
  ASSETS=()
  for f in "${FILES[@]}" SHA256SUMS.txt; do ASSETS+=("$DIST/$f"); done
  gh release create "$TAG" --verify-tag --title "Vesper $VERSION" --notes-file "$DIST/notes.md" "${ASSETS[@]}"
  echo "✓ Published: $(gh release view "$TAG" --json url --jq .url)"
fi
