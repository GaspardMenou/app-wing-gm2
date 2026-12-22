#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export SWIFT_BACKTRACE=enable=no
ulimit -c 0

# SwiftPM occasionally stalls on WSL1. Following child processes changes
# their scheduling. Discard the trace without writing any files.
runner=()
if [[ $(uname -r) == 4.4.*-Microsoft ]] && command -v strace >/dev/null; then
    runner=(strace -f -qq -o /dev/null)
fi

case "${1:-check}" in
    check)
        xtool --version
        swift --version
        swiftc -frontend -parse Package.swift
        sources=()
        for file in Wing.swiftpm/*.swift; do
            if [[ "$file" != Wing.swiftpm/Package.swift ]]; then
                sources+=("$file")
            fi
        done
        swiftc -frontend -parse "${sources[@]}"
        timeout -k 3s 30s "${runner[@]}" swift-package describe --type json | python3 Support/check.py
        ;;
    build)
        timeout -k 10s 15m "${runner[@]}" xtool dev build --configuration release --ipa
        ;;
    *)
        echo 'Usage: bash Support/wing.sh [check|build]' >&2
        exit 2
        ;;
esac
