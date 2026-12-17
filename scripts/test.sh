#!/bin/bash
# Runs the tests. Without full Xcode, Swift doesn't reliably find its own test plugin,
# so this passes the plugin's location when the command line tools are in use.
set -euo pipefail
cd "$(dirname "$0")/.."

plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$plugins" ]; then
    swift test -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
else
    swift test "$@"
fi
