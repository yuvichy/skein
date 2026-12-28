#!/usr/bin/env bash
# Builds the notch app with the Command Line Tools: core and app from their sources into build/app, no Xcode, nothing
# installed or started.
#   app/build.sh          build "build/app/Notch hub.app", signed ad hoc
#   app/build.sh test     build, then run the tests
# Delete when the app is built some other way.
set -euo pipefail

HERE="$(CDPATH= cd -P -- "$(dirname -- "$0")" && pwd -P)"
ROOT="$(dirname "$HERE")"
OUT="$ROOT/build/app"
APP="$OUT/Notch hub.app"
mkdir -p "$OUT" "$APP/Contents/MacOS"
command -v swiftc >/dev/null || { echo "swiftc not found: run xcode-select --install" >&2; exit 1; }

# Command Line Tools 16.x name the module SwiftBridging in two files; hide one of them, as core/build.sh does.
SWIFT_INC="$(dirname "$(dirname "$(xcrun -f swiftc)")")/include/swift"
# The compiler has proven which code runs on the main thread. Asking again at run time, in every small closure, took a third of the time of a page.
FLAGS=(-O -swift-version 6 -target "$(uname -m)-apple-macos15.0" -Xfrontend -disable-dynamic-actor-isolation)
if grep -qs "module SwiftBridging" "$SWIFT_INC/module.modulemap" &&
   grep -qs "module SwiftBridging" "$SWIFT_INC/bridging.modulemap"; then
  : > "$OUT/empty.modulemap"
  printf '{"version":0,"case-sensitive":"false","roots":[{"type":"file","name":"%s","external-contents":"%s"}]}\n' \
    "$SWIFT_INC/module.modulemap" "$OUT/empty.modulemap" > "$OUT/vfs-overlay.yaml"
  FLAGS+=(-vfsoverlay "$OUT/vfs-overlay.yaml" -Xcc -ivfsoverlay -Xcc "$OUT/vfs-overlay.yaml")
fi

cd "$OUT"
# The core takes the longest and changes the least.
if [[ ! -e libHubCore.a || -n "$(find "$ROOT/core/HubCore" -newer libHubCore.a -print -quit)" ]]; then
  swiftc "${FLAGS[@]}" -wmo -enable-testing -parse-as-library -emit-library -static -emit-module -module-name HubCore \
    "$ROOT"/core/HubCore/*.swift -o libHubCore.a
fi
FLAGS+=(-wmo -I . -L . -lHubCore)
# The app, and a tool for pictures and measurements. Of the window code it has only the glass, whose window can never come to the screen.
swiftc "${FLAGS[@]}" -module-name NotchHub "$HERE"/*.swift "$HERE"/window/*.swift -o "$APP/Contents/MacOS/notch-hub" & app=$!
swiftc "${FLAGS[@]}" -module-name HubLab "$HERE"/*.swift "$HERE"/window/Glass.swift "$HERE"/tool/*.swift -o hub-lab & tool=$!
wait $app
wait $tool
cp "$HERE/Info.plist" "$APP/Contents/Info.plist"
# The licences of what others wrote ask for this.
mkdir -p "$APP/Contents/Resources"
cp "$ROOT/THIRD-PARTY.md" "$APP/Contents/Resources/THIRD-PARTY.md"
codesign --force --sign - "$APP" 2>/dev/null
codesign --verify --strict "$APP"

if [[ "${1:-}" == test ]]; then
  # Here the checks stay: a call from another thread ends the run.
  FLAGS=("${FLAGS[@]/-disable-dynamic-actor-isolation/-enable-actor-data-race-checks}")
  swiftc "${FLAGS[@]}" -module-name HubUITests "$HERE"/*.swift "$HERE"/tool/{Render,Scenes,Content,Film,Near,Story}.swift "$HERE"/window/{App,Glass,HotKeys,Panels,SwellPanel,Writing}.swift \
    "$HERE"/tests/*.swift -o hub-ui-tests
  ./hub-ui-tests "${2:-}"
fi
