#!/bin/bash
# Local build of the mod on a Mac: bash tools/build-mac.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$HOME/tg-mod-build/Telegram-iOS"

read -r -p "TG_API_ID: " TG_API_ID
read -r -s -p "TG_API_HASH (hidden while typing): " TG_API_HASH
echo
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
rm -f submodules/TelegramUI/Sources/ModMenu.swift submodules/TelegramUI/Sources/ModTools.swift
git apply --whitespace=nowarn "$HERE"/mod/*.patch

python3 - <<'PY'
import json, os
cfg = json.load(open("build-system/appstore-configuration.json"))
cfg["api_id"] = os.environ["TG_API_ID"].strip()
cfg["api_hash"] = os.environ["TG_API_HASH"].strip()
cfg["premium_iap_product_id"] = ""
json.dump(cfg, open("build-system/mod-configuration.json", "w"), indent=2)
PY

python3 build-system/Make/ImportCertificates.py --path build-system/fake-codesigning/certs
security list-keychains -d user -s temp.keychain "${ORIGINAL_KEYCHAINS[@]}"
python3 "$HERE/tools/renew_profiles.py" build-system/fake-codesigning

python3 -u build-system/Make/Make.py \
  --cacheDir="$HOME/tg-mod-build/cache" \
  --overrideXcodeVersion \
  build \
  --configurationPath=build-system/mod-configuration.json \
  --codesigningInformationPath=build-system/fake-codesigning \
  --configuration=release_arm64 \
  --buildNumber=100001

cp bazel-out/applebin_ios-ios_arm*-opt-ST-*/bin/Telegram/Telegram.ipa "$HOME/Desktop/Telegram.ipa"
echo "Done: ~/Desktop/Telegram.ipa"
