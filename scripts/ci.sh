#!/usr/bin/env bash
# GAWP CI — must stay green at every commit (BUILD.md R5).
# swift-testing macros require the full Xcode toolchain; xcode-select points at
# CommandLineTools on this host, so DEVELOPER_DIR is set here rather than changing
# system state with `xcode-select -s`. Decision logged in BUILD.md.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
echo "── build ──"; swift build
echo "── test  ──"; swift test
echo "── done  ──"
