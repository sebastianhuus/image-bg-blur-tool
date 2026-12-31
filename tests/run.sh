#!/bin/bash
# Headless test of the image pipeline. Usage: tests/run.sh [outputDir]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O -o build/pipeline-test Sources/Processor.swift tests/main.swift
build/pipeline-test "$@"
