#!/bin/bash
# Builds the benchmark against this checkout's transcription package and vocabulary, renders the corpus,
# runs the given modes and scores them (WER, words lost at start/end).
# usage: scripts/dictation-bench/run.sh <work dir> <mode>...   e.g. run.sh /tmp/ws-bench baseline current
# The first run of a new binary compiles the CoreML model for it (minutes); later runs reuse the cache.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
work=${1:?work dir}; shift
pkg="$work/pkg"
mkdir -p "$pkg/Sources/dictation-bench"
cp "$here/main.swift" "$repo/Sources/App/Vocabulary.swift" "$pkg/Sources/dictation-bench/"
cat > "$pkg/Package.swift" <<EOF
// swift-tools-version:5.10
import PackageDescription
let package = Package(
    name: "dictation-bench",
    platforms: [.macOS("14.0")],
    dependencies: [.package(path: "$repo/Packages/WhisperStormTranscription")],
    targets: [.executableTarget(
        name: "dictation-bench",
        dependencies: [.product(name: "WhisperStormTranscription", package: "WhisperStormTranscription")],
        path: "Sources/dictation-bench"
    )]
)
EOF
swift build -c release --package-path "$pkg" 2>&1 | grep -E "error:|Compiling|Build complete" | grep -v Compiling || true
"$here/make-corpus.sh" "$work/corpus" > /dev/null
"$pkg/.build/release/dictation-bench" "$work/corpus" "$@" 2> "$work/bench.log" | tee "$work/results.tsv" > /dev/null
python3 "$here/score.py" "$work/corpus" "$work/results.tsv"
