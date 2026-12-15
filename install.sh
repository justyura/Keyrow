#!/bin/bash
# Install Keyrow only. yabai and skhd are independent tools with their own services and configs.
#   git clone https://github.com/justyura/Keyrow.git && Keyrow/install.sh
#   --build    build from source instead of downloading the latest release
set -euo pipefail

REPO="justyura/Keyrow"
SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="$HOME/Applications"
BUILD=0
for a in "$@"; do case "$a" in --build) BUILD=1;; *) echo "unknown option: $a"; exit 1;; esac; done

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*"; }

mkdir -p "$APP_DIR"
if pgrep -x Keyrow >/dev/null; then
  say "Quitting the running Keyrow"
  pkill -x Keyrow 2>/dev/null || true
  for _ in $(seq 50); do pgrep -x Keyrow >/dev/null || break; sleep 0.2; done
fi

if [ "$BUILD" = 1 ]; then
  say "Building Keyrow from source"
  command -v xcodegen >/dev/null || brew install xcodegen
  (cd "$SRC_DIR" && make build)
  rm -rf "$APP_DIR/Keyrow.app"
  cp -R "$SRC_DIR/build/Build/Products/Release/Keyrow.app" "$APP_DIR/"
else
  say "Downloading the latest release"
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  if curl -fsSL -o "$tmp/Keyrow.zip" "https://github.com/$REPO/releases/latest/download/Keyrow.zip"; then
    rm -rf "$APP_DIR/Keyrow.app"
    ditto -xk "$tmp/Keyrow.zip" "$APP_DIR"
  else
    warn "No release found; building from source instead"
    command -v xcodegen >/dev/null || brew install xcodegen
    (cd "$SRC_DIR" && make build)
    rm -rf "$APP_DIR/Keyrow.app"
    cp -R "$SRC_DIR/build/Build/Products/Release/Keyrow.app" "$APP_DIR/"
  fi
fi

xattr -dr com.apple.quarantine "$APP_DIR/Keyrow.app" 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DIR/Keyrow.app" >/dev/null 2>&1 || true
defaults write com.yura.keyrow launchAtLogin -bool true
open "$APP_DIR/Keyrow.app" || { sleep 2; open "$APP_DIR/Keyrow.app"; }
say "Installed $APP_DIR/Keyrow.app"

cat <<MSG

Done. Grant Keyrow Accessibility access when prompted.
Keyrow does not install or manage yabai, skhd, or their configuration files.
MSG
