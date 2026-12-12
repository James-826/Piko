#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -swift-version 5 Sources/*.swift Tests/Render.swift -o .build/render
.build/render
