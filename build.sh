#!/bin/bash
# Builds rechawk-mcp with swiftc (Command Line Tools are enough; no Xcode, no dependencies).
set -e
cd "$(dirname "$0")"
mkdir -p .build
swiftc -O Sources/RecHawkMCP/*.swift -o .build/rechawk-mcp
echo "Built .build/rechawk-mcp"
