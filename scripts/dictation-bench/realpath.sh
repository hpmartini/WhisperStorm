#!/bin/bash
# Real-path measurement: a WhisperStorm app build records corpus dictations through its microphone path and
# delivers them into a throwaway TextEdit document or Terminal window, exactly as for the user. The audio is
# played into a loopback device selected as WhisperStorm's microphone for the run; push-to-talk (⌥Space) is held
# from the first to the last sample. Prints results.tsv lines (id, "<label>-field" / "<label>-clipboard", s, text).
#
# Only in an agreed window: it quits the running WhisperStorm, changes its microphone setting for the run,
# posts key events and takes focus. Everything is restored at the end (app, microphone, clipboard, front app).
# usage: realpath.sh <label> <app path> <TextEdit|Terminal> <corpus dir> <id>...
set -uo pipefail
label=$1 app=$2 target=$3 corpus=$4; shift 4
here=$(cd "$(dirname "$0")" && pwd)
work=$(cd "$(mktemp -d)" && pwd -P); bin="$work/bin"; mkdir -p "$bin"
for t in play clip locked; do swiftc -O "$here/$t.swift" -o "$bin/$t" 2>/dev/null || { echo "# cannot build $t" >&2; exit 2; }; done
LOOPBACK_NAME="Hue Sync Audio" LOOPBACK_UID="AudioDriverPluginDevice_UID"
DOMAIN=de.martinilabs.WhisperStorm LOG="$HOME/Library/Logs/WhisperStorm.log"
SOCK="$HOME/Library/Application Support/WhisperStorm/control.sock"
front() { osascript -e 'tell application "System Events" to get name of first process whose frontmost is true' 2>/dev/null; }
activate() { osascript -e 'on run argv' -e 'tell application (item 1 of argv) to activate' -e 'end run' "$1" >/dev/null 2>&1; }
quit_ws() { osascript -e 'quit app "WhisperStorm"' >/dev/null 2>&1; for i in $(seq 1 30); do pgrep -x WhisperStorm >/dev/null || return 0; sleep 0.3; done; pkill -x WhisperStorm; sleep 1; }
log() { echo "# $(date +%T) $*" >&2; }

[[ "$("$bin/locked")" == "locked=0" ]] || { log "screen locked, not starting"; exit 3; }
status=$(echo '{"cmd":"status"}' | nc -U -w 5 "$SOCK")
[[ -z "$status" || "$status" == *idle* || "$status" == *success* || "$status" == *error* ]] || { log "WhisperStorm busy ($status), not starting"; exit 4; }
RUNNING_APP=$(ps -axo command | awk '/\/Contents\/MacOS\/WhisperStorm$/ { sub("/Contents/MacOS/WhisperStorm$", ""); print; exit }')
FRONT=$(front)
OLD_MIC=$(defaults read $DOMAIN selectedMicrophoneUID 2>/dev/null)
OLD_MODE=$(defaults read $DOMAIN dictationMode 2>/dev/null)
"$bin/clip" save "$work/clipboard.plist" >/dev/null
pgrep -x "$target" >/dev/null && target_was_running=1 || target_was_running=0

restore() {
    quit_ws
    if [[ -n "$OLD_MIC" ]]; then defaults write $DOMAIN selectedMicrophoneUID "$OLD_MIC"; else defaults delete $DOMAIN selectedMicrophoneUID 2>/dev/null; fi
    if [[ -n "$OLD_MODE" ]]; then defaults write $DOMAIN dictationMode "$OLD_MODE"; else defaults delete $DOMAIN dictationMode 2>/dev/null; fi
    [[ -n "$RUNNING_APP" ]] && open "$RUNNING_APP"
    if [[ $target == TextEdit ]]; then
        osascript -e "tell application \"TextEdit\" to close (every document whose path is \"$work/field.rtf\") saving no" >/dev/null 2>&1
    elif [[ -n "${WID:-}" ]]; then
        osascript -e "tell application \"Terminal\" to close window id $WID saving no" >/dev/null 2>&1
    fi
    [[ $target_was_running == 0 ]] && osascript -e "tell application \"$target\" to quit saving no" >/dev/null 2>&1
    "$bin/clip" restore "$work/clipboard.plist" >/dev/null
    activate "$FRONT"
    log "restored: mic=$(defaults read $DOMAIN selectedMicrophoneUID 2>/dev/null) mode=$(defaults read $DOMAIN dictationMode 2>/dev/null || echo default) app=$RUNNING_APP front=$(front)"
}
trap restore EXIT

quit_ws
defaults write $DOMAIN selectedMicrophoneUID "$LOOPBACK_UID"
# The mode the build is measured in (live by default; DICTATION_MODE=atEnd for the classic path).
defaults write $DOMAIN dictationMode "${DICTATION_MODE:-live}"
launch_mark=$(wc -l < "$LOG")
open "$app"
# Measure the build, not a model compile: no dictation before this instance logged its model as loaded.
loaded=0
for i in $(seq 1 240); do tail -n +$((launch_mark + 1)) "$LOG" | grep -q "loaded in" && { loaded=1; break; }; sleep 0.5; done
if [[ $loaded == 0 ]] && ! tail -n +$((launch_mark + 1)) "$LOG" | grep -q "WHISPER model"; then
    log "build does not log its model load (before #12): its warm-up got 120 s"; loaded=1
fi
[[ $loaded == 1 ]] || { log "model not loaded within 120 s, not dictating"; exit 6; }
log "$label running: $(pgrep -lf 'MacOS/WhisperStorm' | awk '{print $2}')"

if [[ $target == TextEdit ]]; then
    printf '{\\rtf1\\ansi }' > "$work/field.rtf"; open -a TextEdit "$work/field.rtf"
    read_field() { osascript -e "tell application \"TextEdit\" to get text of (first document whose path is \"$work/field.rtf\")"; }
    clear_field() { osascript -e "tell application \"TextEdit\" to set text of (first document whose path is \"$work/field.rtf\") to \"\""; }
else
    WID=$(osascript -e 'tell application "Terminal"' -e 'do script ""' -e 'return id of window 1' -e 'end tell')
    sleep 1.5
    contents() { osascript -e "tell application \"Terminal\" to get contents of selected tab of window id $WID" | sed -e 's/[[:space:]]*$//' | grep -v '^$'; }
    clear_field() { osascript -e 'tell application "System Events" to keystroke "u" using control down'; sleep 0.3; PROMPT=$(contents | tail -1); }
    # Text after the prompt on the last lines; Terminal wraps long lines, so join them without separators.
    read_field() { contents | awk -v p="$PROMPT" 'index($0, p) == 1 { buf = substr($0, length(p) + 1); found = 1; next } found { buf = buf $0 } END { print buf }'; }
fi
for i in 1 2 3 4 5 6; do [[ "$(front)" == "$target" ]] && break; activate "$target"; sleep 0.5; done
[[ "$(front)" == "$target" ]] || { log "$target not in front ($(front)), aborting"; exit 5; }

for id in "$@"; do
    [[ "$(front)" == "$target" ]] || { log "$target lost focus, stopping"; break; }
    [[ "$(front)" == "$target" ]] || { log "$target lost focus, stopping"; break; }
    clear_field >/dev/null
    printf '' | pbcopy
    mark=$(wc -l < "$LOG")
    started=$(date +%s)
    "$bin/play" "$LOOPBACK_NAME" "$corpus/$id.wav" --ptt "$target"
    for i in $(seq 1 120); do tail -n +$((mark + 1)) "$LOG" | grep -qE "INSERT |TRANSCRIPTION (FAILED|TIMED OUT)|INSERT live" && break; sleep 0.25; done
    sleep 0.8
    field=$(read_field | tr '\n' ' ')
    clipboard=$(pbpaste | tr '\n' ' ')
    seconds=$(( $(date +%s) - started ))
    printf '%s\t%s-field\t%s\t%s\n' "$id" "$label" "$seconds" "$field"
    printf '%s\t%s-clipboard\t%s\t%s\n' "$id" "$label" "$seconds" "$clipboard"
    tail -n +$((mark + 1)) "$LOG" | grep -E "START|STOP|TRANSCRIBED|TIMED OUT|LIVE final|INSERT" | sed "s/^/# $id /" >&2
done
