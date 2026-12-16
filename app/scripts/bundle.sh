#!/bin/sh
# Build OpenSkydive.app and FixtureApp.app into app/build/.
#
#   scripts/bundle.sh                  release build, ad-hoc signature
#   OPENSKYDIVE_CONFIG=debug scripts/bundle.sh debug build (faster, smaller disk use)
#   OPENSKYDIVE_SIGN_ID="Developer ID Application: Name (TEAMID)" scripts/bundle.sh
#                                      Developer ID signature with hardened runtime
#                                      and a secure timestamp (ready to notarize)
#
# Notarization is a separate, manual step (xcrun notarytool); this script never
# uploads anything.
set -eu
cd "$(dirname "$0")/.."

CONFIG="${OPENSKYDIVE_CONFIG:-release}"
SIGN_ID="${OPENSKYDIVE_SIGN_ID:-}"
OUT="build"

echo "==> swift build -c $CONFIG (OpenSkydiveApp, FixtureApp, openskydive-client)"
scripts/swiftpm.sh build -c "$CONFIG" --product OpenSkydiveApp
scripts/swiftpm.sh build -c "$CONFIG" --product FixtureApp
scripts/swiftpm.sh build -c "$CONFIG" --product openskydive-client
BIN="$(scripts/swiftpm.sh build -c "$CONFIG" --show-bin-path)"

make_app() {
  name="$1"; exe="$2"; plist="$3"; ents="$4"
  app="$OUT/$name.app"
  rm -rf "$app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$BIN/$exe" "$app/Contents/MacOS/$name"
  cp "$plist" "$app/Contents/Info.plist"
  if [ "$name" = OpenSkydive ]; then
    cp Resources/OpenSkydive.icns Resources/OpenSkydiveTemplate.png \
      Resources/OpenSkydiveTemplate@2x.png "$app/Contents/Resources/"
  fi
  printf 'APPL????' > "$app/Contents/PkgInfo"
  if [ -n "$SIGN_ID" ]; then
    codesign --force --options runtime --timestamp --entitlements "$ents" --sign "$SIGN_ID" "$app"
  else
    codesign --force --options runtime --entitlements "$ents" --sign - "$app"
  fi
  codesign --verify --strict "$app"
  echo "    built $app ($(codesign -dv "$app" 2>&1 | grep -E '^(Identifier|Signature)' | tr '\n' ' '))"
}

mkdir -p "$OUT"
make_app "OpenSkydive" OpenSkydiveApp Resources/OpenSkydive-Info.plist Resources/OpenSkydive.entitlements
make_app "FixtureApp" FixtureApp Resources/FixtureApp-Info.plist Resources/FixtureApp.entitlements
# Headless client next to the apps, same signature.
cp "$BIN/openskydive-client" "$OUT/openskydive-client"
if [ -n "$SIGN_ID" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$OUT/openskydive-client"
else
  codesign --force --options runtime --sign - "$OUT/openskydive-client"
fi

plutil -lint "$OUT/OpenSkydive.app/Contents/Info.plist" "$OUT/FixtureApp.app/Contents/Info.plist" >/dev/null
echo "==> done: $OUT/OpenSkydive.app $OUT/FixtureApp.app $OUT/openskydive-client"
if [ -z "$SIGN_ID" ]; then
  echo "    ad-hoc signed; set OPENSKYDIVE_SIGN_ID to sign with a Developer ID (then notarize with xcrun notarytool)"
fi
