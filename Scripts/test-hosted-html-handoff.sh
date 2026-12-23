#!/bin/bash
set -euo pipefail
if [[ "${GITHUB_ACTIONS:-}" != true || "${RUNNER_ENVIRONMENT:-}" != github-hosted ]]; then
  echo "This integration test runs only on a disposable GitHub-hosted macOS runner." >&2
  exit 1
fi
cd "$(dirname "$0")/.."
root="$(mktemp -d "$RUNNER_TEMP/browsify-html-fixture.XXXXXX")"
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/Receiver.app/Contents/MacOS" "$root/input"
cat > "$root/Receiver.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>to.yumi.Browsify.HTMLReceiverFixture</string>
<key>CFBundleExecutable</key><string>Receiver</string>
<key>CFBundleName</key><string>Receiver</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>None</string>
<key>LSItemContentTypes</key><array><string>public.html</string></array>
</dict></array>
</dict></plist>
PLIST
printf '%s\n' '<html><body><link rel="stylesheet" href="resource.css"></body></html>' > "$root/input/report 日本語 space.html"
printf '%s\n' 'body { color: black; }' > "$root/input/resource.css"
xcrun swiftc Scripts/Fixtures/HTMLReceiver.swift -o "$root/Receiver.app/Contents/MacOS/Receiver"
xcrun swiftc Scripts/Fixtures/LaunchHTML.swift -o "$root/launch-html"
xcodebuild -project Browsify.xcodeproj -scheme Browsify -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$root/build" \
  CODE_SIGNING_ALLOWED=NO PRODUCT_BUNDLE_IDENTIFIER=to.yumi.Browsify.HTMLFixture build
"$root/launch-html" "$root/build/Build/Products/Debug/Browsify.app" "$root"
