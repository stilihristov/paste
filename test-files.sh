#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/swift-cache
cat Paste.swift FileTests.swift > .build/main.swift
swiftc -D FILE_TESTS -module-cache-path .build/swift-cache .build/main.swift -o .build/FileTests
.build/FileTests
