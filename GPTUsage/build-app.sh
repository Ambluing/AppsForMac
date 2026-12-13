#!/bin/sh
set -eu
cd "$(dirname "$0")"

# Use a writable location for compiler caches and intermediate files.
build_dir="${GPTQUOTA_BUILD_DIR:-$PWD/.build}"
mkdir -p "$build_dir/module-cache"
export CLANG_MODULE_CACHE_PATH="$build_dir/module-cache"
swift build --scratch-path "$build_dir" --disable-sandbox -c release -debug-info-format none
binary_dir=$(swift build --scratch-path "$build_dir" --disable-sandbox -c release -debug-info-format none --show-bin-path)
staging=$(mktemp -d "${TMPDIR:-/tmp}/gptquota-app.XXXXXX")
trap 'rm -rf "$staging"' EXIT
app="$staging/GPTQuotaBar.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$PWD/dist"
ditto --noextattr --norsrc Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
install -m 755 "$binary_dir/GPTQuotaBar" "$app/Contents/MacOS/GPTQuotaBar"
install -m 644 Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
ditto --noextattr --norsrc "$app" "$PWD/dist/GPTQuotaBar.app"
printf '%s\n' "$PWD/dist/GPTQuotaBar.app"
