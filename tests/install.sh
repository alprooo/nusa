#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export FIXTURE="$TMP/release"
export NUSA_DEST="$TMP/Applications"
VERSION="$(plutil -extract CFBundleShortVersionString raw -o - dist/Nusa.app/Contents/Info.plist)"
export FIXTURE_URL="https://github.com/example/nusa/releases/download/mac-v$VERSION"
mkdir "$FIXTURE" "$TMP/bin"
cp dist/Nusa-macOS.zip dist/Nusa-macOS.zip.sha256 "$FIXTURE/"

# Serve the real build from disk while checking that the installer requests the pinned URLs.
cat > "$TMP/bin/curl" <<'SH'
#!/bin/sh
set -eu
[ "$1" = --disable ]
shift 9
case "$1" in
  "$FIXTURE_URL/Nusa-macOS.zip"|"$FIXTURE_URL/Nusa-macOS.zip.sha256") ;;
  *) exit 1 ;;
esac
[ "$2" = -o ]
cp "$FIXTURE/${1##*/}" "$3"
SH
chmod +x "$TMP/bin/curl"
export PATH="$TMP/bin:$PATH"

sh install.sh example/nusa "mac-v$VERSION"
codesign --verify --deep --strict "$NUSA_DEST/Nusa.app"
xattr -p com.apple.quarantine "$NUSA_DEST/Nusa.app" | grep -q '^0081;'

# A corrupt download must preserve the existing app.
touch "$NUSA_DEST/Nusa.app/existing-install"
printf 'corrupt ZIP\n' >> "$FIXTURE/Nusa-macOS.zip"
if sh install.sh example/nusa "mac-v$VERSION" > "$TMP/rejected.log" 2>&1; then
  echo "Installer accepted an invalid checksum." >&2
  exit 1
fi
grep -q 'Checksum verification failed' "$TMP/rejected.log"
test -f "$NUSA_DEST/Nusa.app/existing-install"

# A valid reinstall replaces the old bundle and removes staging.
cp dist/Nusa-macOS.zip "$FIXTURE/"
sh install.sh example/nusa "mac-v$VERSION"
test ! -e "$NUSA_DEST/Nusa.app/existing-install"
test ! -e "$NUSA_DEST/.Nusa-install"
