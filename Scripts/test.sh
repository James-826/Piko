#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -swift-version 5 Sources/Library.swift Sources/Capture.swift Sources/Desk.swift Tests/Checks.swift -o .build/checks
.build/checks
