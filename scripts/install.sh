#!/bin/zsh
# Builds Hush and puts it in ~/Applications.
set -e
cd "${0:A:h}/.."
command -v xcodegen >/dev/null || { echo "Needs xcodegen: brew install xcodegen"; exit 1; }
xcodegen -q
xcodebuild build -project Hush.xcodeproj -scheme Hush -configuration Release -derivedDataPath build -destination 'platform=macOS,arch=arm64' -quiet
pkill -x Hush || true
mkdir -p ~/Applications
rsync -a --delete build/Build/Products/Release/Hush.app ~/Applications/
open ~/Applications/Hush.app --args --settings
echo "Hush is in your notch."
