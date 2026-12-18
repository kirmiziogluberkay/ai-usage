#!/bin/bash
set -e
cd "$(dirname "$0")"
echo "Building Usage.app…"
mkdir -p Usage.app/Contents/MacOS
swiftc -framework WebKit -o Usage.app/Contents/MacOS/Usage ai_usage.swift 2>&1
pkill -f "Usage.app/Contents/MacOS/Usage" 2>/dev/null && sleep 1 || true
echo "Launching Usage.app…"
open Usage.app
