#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

# The widget gallery needs an Apple-signed identity. Keep team IDs out of the project.
identity="${SIGNING_IDENTITY:-Developer ID Application}"
if [[ -z "${SIGNING_IDENTITY:-}" ]] && ! security find-certificate -c "$identity" >/dev/null 2>&1; then
    identity="Apple Development"
fi
team="${DEVELOPMENT_TEAM:-$(security find-certificate -c "$identity" -p |
    openssl x509 -noout -subject -nameopt multiline |
    awk '/organizationalUnitName/ {print $NF}' || true)}"
if [[ -z "$team" ]]; then
    echo "Select a signing identity and team, or run the floating panel from Xcode." >&2
    exit 1
fi

xcodebuild -project "Disk Space.xcodeproj" -scheme "Disk Space" -configuration Release \
    -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath .build/DerivedData \
    CODE_SIGN_IDENTITY="$identity" DEVELOPMENT_TEAM="$team" OTHER_CODE_SIGN_FLAGS="--timestamp=none" build

app=".build/DerivedData/Build/Products/Release/Disk Space.app"
codesign --verify --deep --strict "$app"
echo "Built $PWD/$app"
