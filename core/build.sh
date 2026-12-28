#!/usr/bin/env bash
# Builds the data core with swiftc from the Command Line Tools: the library HubCore, the program
# `hub` and its tests, all into build/core. Nothing is installed.
#   core/build.sh          build
#   core/build.sh test     build, then run the tests (on scratch home folders only)
# Delete when the app has a build of its own that includes this.
set -euo pipefail

HERE="$(CDPATH= cd -P -- "$(dirname -- "$0")" && pwd -P)"
OUT="$(dirname "$HERE")/build/core"
mkdir -p "$OUT"
command -v swiftc >/dev/null || { echo "swiftc not found: run xcode-select --install" >&2; exit 1; }

# Command Line Tools 16.x name the module SwiftBridging in two files, so a plain build fails with
# "redefinition of module 'SwiftBridging'". Hide one of them for this build only.
SWIFT_INC="$(dirname "$(dirname "$(xcrun -f swiftc)")")/include/swift"
FLAGS=(-O -swift-version 6 -target "$(uname -m)-apple-macos15.0")
if grep -qs "module SwiftBridging" "$SWIFT_INC/module.modulemap" &&
   grep -qs "module SwiftBridging" "$SWIFT_INC/bridging.modulemap"; then
  : > "$OUT/empty.modulemap"
  printf '{"version":0,"case-sensitive":"false","roots":[{"type":"file","name":"%s","external-contents":"%s"}]}\n' \
    "$SWIFT_INC/module.modulemap" "$OUT/empty.modulemap" > "$OUT/vfs-overlay.yaml"
  FLAGS+=(-vfsoverlay "$OUT/vfs-overlay.yaml" -Xcc -ivfsoverlay -Xcc "$OUT/vfs-overlay.yaml")
fi

cd "$OUT"
swiftc "${FLAGS[@]}" -wmo -parse-as-library -emit-library -static -emit-module -module-name HubCore \
  "$HERE"/HubCore/*.swift -o libHubCore.a
swiftc "${FLAGS[@]}" -I . -L . -lHubCore "$HERE"/hub/main.swift -o hub
[[ "${1:-}" == test ]] || exit 0
swiftc "${FLAGS[@]}" -I . -L . -lHubCore "$HERE"/tests/*.swift -o hub-tests
exec ./hub-tests "$OUT/hub"
