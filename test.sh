#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc -target arm64-apple-macosx14.0 Sources/{Monitor,Closer,Remote,Panel,Antigravity,Claude}.swift Tests/*.swift -o "$tmp/check"
"$tmp/check" "$@"
