#!/bin/bash
# Renders corpus.txt to 16 kHz mono WAVs with the macOS German voices and trims silence at both ends, so speech
# starts at the first sample and stops at the last (a dictation spoken right after key-down until key-up).
# usage: make-corpus.sh <out dir>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${1:?out dir}
mkdir -p "$out"
grep -v '^#' "$here/corpus.txt" | while IFS='|' read -r id voice text; do
    [[ -z "$id" ]] && continue
    [[ -f "$out/$id.wav" ]] && continue
    say -v "$voice" -o "$out/$id.raw.wav" --data-format=LEF32@16000 "$text"
    # areverse twice trims the tail with the same filter as the head.
    ffmpeg -loglevel error -y -i "$out/$id.raw.wav" \
        -af "silenceremove=start_periods=1:start_threshold=-45dB,areverse,silenceremove=start_periods=1:start_threshold=-45dB,areverse" \
        -ac 1 -ar 16000 -c:a pcm_f32le "$out/$id.wav"
    rm "$out/$id.raw.wav"
    printf '%s\t%s\n' "$id" "$text" > "$out/$id.txt"
done
for f in "$out"/*.wav; do printf '%s %.1f s\n' "$(basename "$f" .wav)" "$(afinfo "$f" | awk '/estimated duration/{print $3}')"; done
