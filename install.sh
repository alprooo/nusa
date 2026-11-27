#!/bin/sh
set -e

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[ "$#" -eq 2 ] || fail "Usage: ./install.sh OWNER/REPO mac-vX.Y.Z"
REPO=$1
TAG=$2
case "$REPO" in *[!A-Za-z0-9_./-]*) fail "Invalid GitHub repository." ;; esac
case "$TAG" in *[!a-z0-9.-]*) fail "Invalid release tag." ;; esac
printf '%s\n' "$REPO" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_][A-Za-z0-9_.-]*$' ||
  fail "Use a GitHub repository in OWNER/REPO format."
printf '%s\n' "$TAG" | grep -Eq '^mac-v[0-9]+\.[0-9]+\.[0-9]+$' ||
  fail "Use a versioned macOS tag such as mac-v1.0.1."

[ "$(uname)" = Darwin ] || fail "This installer requires macOS."
MACOS="$(sw_vers -productVersion)"
[ "${MACOS%%.*}" -ge 14 ] || fail "Nusa requires macOS 14 or newer. This Mac is running $MACOS."

DEST="${NUSA_DEST:-/Applications}"
if [ -z "${NUSA_DEST:-}" ] && [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; fi
case "$DEST" in /*) ;; *) fail "NUSA_DEST must be an absolute path." ;; esac
TARGET="$DEST/Nusa.app"
STAGE=""
TMP="$(mktemp -d)"

cleanup() {
  if [ -n "$STAGE" ]; then
    if [ -e "$STAGE/previous.app" ] || [ -L "$STAGE/previous.app" ]; then
      if [ ! -e "$TARGET" ] && [ ! -L "$TARGET" ]; then
        mv "$STAGE/previous.app" "$TARGET" || true
      fi
    fi
    if [ -e "$STAGE/previous.app" ] || [ -L "$STAGE/previous.app" ]; then
      printf 'Previous app kept at %s/previous.app\n' "$STAGE" >&2
    else
      rm -rf "$STAGE"
    fi
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

BASE="https://github.com/$REPO/releases/download/$TAG"
ZIP=Nusa-macOS.zip
for ASSET in "$ZIP" "$ZIP.sha256"; do
  curl --disable --fail --silent --show-error --location \
    --proto '=https' --proto-redir '=https' "$BASE/$ASSET" -o "$TMP/$ASSET"
done

# Verify exactly one checksum for the expected file before unpacking.
EXPECTED="$(awk -v name="$ZIP" '
  NR == 1 && NF == 2 && length($1) == 64 && $1 ~ /^[0-9A-Fa-f]+$/ && $2 == name {
    digest = tolower($1)
  }
  END { if (NR != 1 || !length(digest)) exit 1; print digest }
' "$TMP/$ZIP.sha256")" || fail "Invalid checksum file."
(cd "$TMP" && printf '%s  %s\n' "$EXPECTED" "$ZIP" | shasum -a 256 -c) ||
  fail "Checksum verification failed."

ditto -x -k "$TMP/$ZIP" "$TMP"
APP="$TMP/Nusa.app"
PLIST="$APP/Contents/Info.plist"
[ -d "$APP" ] && [ ! -L "$APP" ] || fail "The ZIP did not contain a Nusa app bundle."
[ "$(plutil -extract CFBundleIdentifier raw -o - "$PLIST")" = site.faquloh.nusa ] &&
[ "$(plutil -extract CFBundleShortVersionString raw -o - "$PLIST")" = "${TAG#mac-v}" ] ||
  fail "The package identity or version does not match the release."
codesign --verify --deep --strict "$APP" || fail "The app's code signature is invalid."

mkdir -p "$DEST"
mkdir "$DEST/.Nusa-install" ||
  fail "Could not create $DEST/.Nusa-install. Check permissions or another installation."
STAGE="$DEST/.Nusa-install"
ditto "$APP" "$STAGE/Nusa.app"
# curl does not mark downloads as quarantined. Mark the staged app for Gatekeeper.
xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");Nusa Installer;" "$STAGE/Nusa.app"

if [ -e "$TARGET" ] || [ -L "$TARGET" ]; then
  mv "$TARGET" "$STAGE/previous.app"
fi
mv "$STAGE/Nusa.app" "$TARGET"
if [ -e "$STAGE/previous.app" ] || [ -L "$STAGE/previous.app" ]; then
  rm -rf "$STAGE/previous.app"
fi
printf 'Nusa installed at %s. Open it from Finder when ready.\n' "$TARGET"
