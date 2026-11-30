#!/bin/zsh
# Builds a signed, notarized Hush.dmg in build/release. It never uploads anything.
#   ./scripts/release.sh              needs a "Developer ID Application" certificate and:
#                                     xcrun notarytool store-credentials hush
#   ./scripts/release.sh --rehearse   same steps, ad-hoc signed, no notarization (don't share it)
set -euo pipefail
cd "${0:A:h}/.."
rehearse=${1:-}
out=build/release; app=$out/Hush.app; dmg=$out/Hush.dmg
if [[ $rehearse == --rehearse ]]; then
  sign=(MAC_SIGN=- DEVELOPMENT_TEAM=)
else
  id=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
  [[ -n $id ]] || { echo "No Developer ID Application certificate. Xcode > Settings > Accounts > Manage Certificates > + "; exit 1; }
  xcrun notarytool history --keychain-profile hush >/dev/null 2>&1 || { echo "Run first: xcrun notarytool store-credentials hush"; exit 1; }
  sign=("MAC_SIGN=$id" "OTHER_CODE_SIGN_FLAGS=--timestamp")
fi
xcodegen -q
rm -rf $out; mkdir -p $out/stage
xcodebuild build -project Hush.xcodeproj -scheme Hush -configuration Release -derivedDataPath build/rel \
  -destination 'generic/platform=macOS' ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  DEBUG_INFORMATION_FORMAT=dwarf-with-dsym DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=all STRIP_SWIFT_SYMBOLS=YES \
  OTHER_SWIFT_FLAGS="-file-prefix-map $PWD=." $sign -quiet
ditto build/rel/Build/Products/Release/Hush.app $app

codesign --verify --deep --strict $app
for bin in $app/Contents/MacOS/{Hush,hush-hook}; do
  [[ $(lipo -archs $bin) == *arm64* && $(lipo -archs $bin) == *x86_64* ]] || { echo "$bin is not universal"; exit 1; }
  # captured first: grep -q closing the pipe early would look like a failure under pipefail
  info=$(codesign -dv $bin 2>&1); ents=$(codesign -d --entitlements - $bin 2>/dev/null || true)
  [[ $info == *flags=*runtime* ]] || { echo "$bin lacks the hardened runtime"; exit 1; }
  [[ $ents != *get-task-allow* ]] || { echo "$bin has a debug entitlement"; exit 1; }
done
! grep -rqa "HUSH_RENDER" $app || { echo "debug code found in the release"; exit 1; }
! grep -rqaE "/Users/$USER/" $app || { echo "a path from your home folder is inside the app"; exit 1; }

if [[ $rehearse != --rehearse ]]; then
  ditto -c -k --keepParent $app $out/Hush.zip
  xcrun notarytool submit $out/Hush.zip --keychain-profile hush --wait
  xcrun stapler staple $app
  rm $out/Hush.zip
fi
ditto $app $out/stage/Hush.app
ln -s /Applications $out/stage/Applications
hdiutil create -quiet -volname Hush -srcfolder $out/stage -format UDZO -ov $dmg
rm -rf $out/stage
if [[ $rehearse != --rehearse ]]; then
  codesign --sign "$id" --timestamp $dmg
  xcrun notarytool submit $dmg --keychain-profile hush --wait
  xcrun stapler staple $dmg
  spctl --assess --type execute -v $app
  spctl --assess --type open --context context:primary-signature -v $dmg
fi
shasum -a 256 $dmg
