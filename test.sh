#!/bin/bash
# Builds the sources (without main.swift) together with the tests and runs them. No Xcode needed.
set -e
cd "$(dirname "$0")"
OUT="$(mktemp -d)/rechawk-mcp-tests"
swiftc $(ls Sources/RecHawkMCP/*.swift | grep -v main.swift) Tests/*.swift -o "$OUT" -parse-as-library
"$OUT"
