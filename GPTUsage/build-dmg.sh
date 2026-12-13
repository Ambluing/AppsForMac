#!/bin/sh
set -eu
cd "$(dirname "$0")"

app="$PWD/dist/GPTQuotaBar.app"
image="$PWD/dist/GPTQuotaBar.dmg"


staging=$(mktemp -d "${TMPDIR:-/tmp}/gptquota-dmg.XXXXXX")
trap 'rm -rf "$staging"' EXIT
mkdir "$staging/volume"
ditto --noextattr --norsrc "$app" "$staging/volume/GPTQuotaBar.app"
codesign --verify --strict "$staging/volume/GPTQuotaBar.app"
ln -s /Applications "$staging/volume/Applications"
hdiutil create -volname "GPT Quota Bar" -srcfolder "$staging/volume" \
    -fs HFS+ -format UDZO "$staging/GPTQuotaBar.dmg"
hdiutil verify "$staging/GPTQuotaBar.dmg"
mv -f "$staging/GPTQuotaBar.dmg" "$image"
printf '%s\n' "$image"
