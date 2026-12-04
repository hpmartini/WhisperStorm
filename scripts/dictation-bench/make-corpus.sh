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
# Pause dictations: sentences joined by room noise of the given length.
grep -v '^#' "$here/corpus-pauses.txt" | while IFS='|' read -r id voice pause rest; do
    [[ -z "$id" || -f "$out/$id.wav" ]] && continue
    parts=() inputs=() i=0
    while IFS= read -r sentence; do
        [[ -z "$sentence" ]] && continue
        say -v "$voice" -o "$out/$id.$i.wav" --data-format=LEF32@16000 "$sentence"
        parts+=("$sentence"); inputs+=(-i "$out/$id.$i.wav"); i=$((i + 1))
    done < <(printf '%s\n' "$rest" | sed 's/||/\n/g')
    filter="" n=0
    for ((k = 0; k < i; k++)); do
        filter+="[$k:a]silenceremove=start_periods=1:start_threshold=-45dB,areverse,silenceremove=start_periods=1:start_threshold=-45dB,areverse[s$k];"
        if ((k < i - 1)); then filter+="anoisesrc=d=$pause:c=pink:a=0.004:r=16000[n$k];"; fi
    done
    for ((k = 0; k < i; k++)); do filter+="[s$k]"; n=$((n + 1)); if ((k < i - 1)); then filter+="[n$k]"; n=$((n + 1)); fi; done
    filter+="concat=n=$n:v=0:a=1[out]"
    ffmpeg -loglevel error -y "${inputs[@]}" -filter_complex "$filter" -map "[out]" -ac 1 -ar 16000 -c:a pcm_f32le "$out/$id.wav"
    rm -f "$out/$id".[0-9]*.wav
    printf '%s\t%s\n' "$id" "${parts[*]}" > "$out/$id.txt"
done
for f in "$out"/*.wav; do printf '%s %.1f s\n' "$(basename "$f" .wav)" "$(afinfo "$f" | awk '/estimated duration/{print $3}')"; done
