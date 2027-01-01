#!/bin/bash
# Local build of the mod on a Mac: bash tools/build-mac.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$HOME/tg-mod-build/Telegram-iOS"

# Metal shaders need a separate Xcode component. Check before anything slow starts.
if ! xcrun metal --version >/dev/null 2>&1; then
  echo "Metal Toolchain is missing, downloading it now..."
  xcodebuild -downloadComponent MetalToolchain
  xcrun --kill-cache
  if ! xcrun metal --version; then
    xcodebuild -showComponent MetalToolchain || true
    echo "Metal Toolchain still does not work. Send the output above." >&2
    exit 1
  fi
fi
echo "Metal Toolchain: OK"

# Keys are kept on this Mac only, outside the repository.
KEYS="$HOME/tg-mod-build/keys"
TG_API_ID=""
TG_API_HASH=""
if [ -f "$KEYS" ]; then
  { read -r TG_API_ID; read -r TG_API_HASH; } < "$KEYS"
  echo "Saved api_id: $TG_API_ID"
  echo "Saved api_hash: $TG_API_HASH"
  read -r -p "Use these keys? Enter = yes, n = type new ones: " answer
  if [ "$answer" = "n" ]; then
    TG_API_ID=""
    TG_API_HASH=""
  fi
fi
while ! [[ "$TG_API_ID" =~ ^[0-9]+$ ]]; do
  read -r -p "api_id (digits only): " TG_API_ID
  TG_API_ID="${TG_API_ID//[[:space:]]/}"
done
while ! [[ "$TG_API_HASH" =~ ^[0-9a-f]{32}$ ]]; do
  read -r -p "api_hash (32 characters, 0-9 and a-f): " TG_API_HASH
  TG_API_HASH="${TG_API_HASH//[[:space:]]/}"
done
mkdir -p "$HOME/tg-mod-build"
(umask 077; printf '%s\n%s\n' "$TG_API_ID" "$TG_API_HASH" > "$KEYS")
export TG_API_ID TG_API_HASH

# Remember the keychain list so it is put back exactly as it was.
ORIGINAL_KEYCHAINS=()
while IFS= read -r line; do
  line="${line#*\"}"
  ORIGINAL_KEYCHAINS+=("${line%\"*}")
done < <(security list-keychains -d user)

restore() {
  security list-keychains -d user -s "${ORIGINAL_KEYCHAINS[@]}"
  security delete-keychain temp.keychain >/dev/null 2>&1 || true
}
trap restore EXIT

if [ ! -d "$SRC/.git" ]; then
  mkdir -p "$(dirname "$SRC")"
  git clone --depth 1 --branch release-13.5 --recurse-submodules --shallow-submodules -j8 \
    https://github.com/TelegramMessenger/Telegram-iOS.git "$SRC"
fi
cd "$SRC"

# Start from clean sources, then apply the mod.
git checkout -q -- .
rm -f submodules/TelegramUI/Sources/ModMenu.swift submodules/TelegramUI/Sources/ModTools.swift submodules/TelegramUI/Sources/ModPro.swift submodules/TelegramUI/Sources/ModOwner.swift
git apply --whitespace=nowarn "$HERE/mod/mod.patch"
cp "$HERE/mod/icon/Oval.svg" "$HERE/mod/icon/Plane.svg" Telegram/Telegram-iOS/Telegram.icon/Assets/

# A bundle id other than the real Telegram's (ph.telegra.Telegraph): reusing
# theirs made the build enable Apple Pay/CarPlay entitlements the self-signed
# profile was never granted, and collides with a real Telegram install on the
# same device. Reused across builds so reinstalling keeps the same app.
BUNDLE_ID_FILE="$HOME/tg-mod-build/bundle-id"
if [ -f "$BUNDLE_ID_FILE" ]; then
  NEW_BUNDLE_ID="$(cat "$BUNDLE_ID_FILE")"
else
  NEW_BUNDLE_ID="org.$(openssl rand -hex 8).TelegramMod"
  echo "$NEW_BUNDLE_ID" > "$BUNDLE_ID_FILE"
fi
echo "Bundle id: $NEW_BUNDLE_ID"

python3 - "$NEW_BUNDLE_ID" <<'PY'
import json, os, sys
cfg = json.load(open("build-system/appstore-configuration.json"))
cfg["api_id"] = os.environ["TG_API_ID"].strip()
cfg["api_hash"] = os.environ["TG_API_HASH"].strip()
cfg["premium_iap_product_id"] = ""
cfg["bundle_id"] = sys.argv[1]
# Our random bundle id has no real iCloud container registered with Apple for it
# (the entitlement would declare iCloud.<bundle_id>, but nothing backs that for a
# self-signed build), and Telegram's own CloudKit init hits a hard fatalError when
# the entitlement doesn't match a real container -- this was the actual black-screen
# crash (confirmed from a device crash log: trapped inside CloudKit, called from
# TelegramCoreFramework during startup). Disabling iCloud removes the entitlement
# and the code path entirely.
cfg["enable_icloud"] = False
json.dump(cfg, open("build-system/mod-configuration.json", "w"), indent=2)
PY

python3 build-system/Make/ImportCertificates.py --path build-system/fake-codesigning/certs
security list-keychains -d user -s temp.keychain "${ORIGINAL_KEYCHAINS[@]}"
python3 "$HERE/tools/renew_profiles.py" build-system/fake-codesigning "$NEW_BUNDLE_ID"

python3 -u build-system/Make/Make.py \
  --cacheDir="$HOME/tg-mod-build/cache" \
  --overrideXcodeVersion \
  build \
  --configurationPath=build-system/mod-configuration.json \
  --codesigningInformationPath=build-system/fake-codesigning \
  --configuration=release_arm64 \
  --buildNumber=100001

cp bazel-bin/Telegram/Telegram.ipa "$HOME/Desktop/LeshaGram.ipa"
echo "Done: ~/Desktop/LeshaGram.ipa"
