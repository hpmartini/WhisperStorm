# TASK.md — Issue Log

## 2026-11-30 — Live dictation: cut-off and garbled text in the field

### Issue
Since live dictation (#7, 24.11.) Hape had to fix nearly every dictation:
start or end missing, text replaced while speaking, final text "mostly
garbage".

### Root cause (measured, see `scripts/dictation-bench/`)
- **Final Whisper text is not it.** Corpus of 26 German dictations
  (1–80 s, domain terms, speech at the first and last sample), real
  large-v3 turbo model, final-text step of each build: baseline (classic,
  no prompt) WER 6.9 %, #12 (whole pass + vocabulary prompt) 5.8 %, both
  with 0 dictations losing words at start or end. Only #7–#9 (chunks joined)
  were worse: 14.6 %, one dictation lost its last 32 words.
- **Timeout fallback (#12) is not it**: 0 of 133 dictations since the
  install missed the final-pass deadline. Twice (24.11. 21:11, 26.11.
  19:04) an empty Whisper pass silently left the live text instead.
- **The way into the field is it.** In the same 133 dictations the live
  preview was typed into other apps and corrected 219 times with Backspace;
  29 typing locks (14 cursorMoved, 8 userInput, 7 focusChanged); in 22
  dictations (17 %) the lock came after typing, so the field kept Apple's
  preview (≈ 29 % WER) while the clipboard had the final text. Typing into
  Electron apps and terminals cannot be verified (no Accessibility text),
  so a dropped character makes every later Backspace count wrong.
- **Start of the recording**: live builds awaited the session set-up
  (Whisper actor hop, an Accessibility query of the front app, up to
  186 ms measured) before starting the capture, so the first words could
  miss the recording.
- **Vocabulary prompt in pauses** (Hape's dictation 15:25:44Z, quoted
  "… Glossar: BÖ, bzw. Eine Mockup-Szene … Glossar: Thank you."): its
  recording replayed through the live chunks with the "Glossar: …" prompt
  reproduces it ("Glossar: BÖ bzw. …", "Glossar: I'll be back.", a prompt
  list, missing words). The whole pass was clean. In the pause corpus the
  prompt also cost p04 its first word ("Okay."). The c246717 noise filter
  dropped a dictation that was only "Thank you." regardless of whether it
  was spoken.

### Fix
- The live preview shows Apple's words in the overlay only; nothing is
  typed while recording, the clipboard is untouched.
- Every recording ends like the classic mode: one Whisper pass over the
  whole recording, pasted once with Cmd+V; field and clipboard identical.
- The capture starts first; the preview attaches afterwards.
- The final pass keeps a deadline once the model is loaded; if missed,
  nothing is pasted and the error says the unchecked preview was copied.
- Vocabulary terms are no longer a Whisper prompt; they and the
  `wrong → right` rules apply after the run.
- Whisper segments: a leading prompt label and prompt-only lists are
  dropped (for callers that still pass a prompt). Stock noise phrases stay
  handled as in c246717: only a whole result that is nothing but such a
  phrase is dropped. A per-segment gate on Whisper's confidence was
  measured and rejected: on pure room noise WhisperKit reports "Thank" /
  "you" with no_speech 0.00 and avg_logprob ≈ −0.15. Known gap: a
  dictation that is only a spoken "Thank you." is dropped too; the
  replacement is a per-segment audio-energy gate.
- Existing vocabulary files keep their old header and do not get the new
  default rule `DATIF → DATEV`; add it by hand (menu bar → Vocabulary…).
- Removed: LiveFieldTyper, FieldSync, ClipboardMirror, user-input watching.

## 2026-11-25 — Every dictation hangs in "transcribing" after installing PR #11

### Issue
Right after installing #11 (and again after a restart) each live dictation
stopped at `STOP …`: no `WHISPER in`, phase `transcribing` for good, every
later start `ignored: already transcribing`.

### Root cause
Not the vocabulary file (created at the first dictation, read fine; tests
for missing and present file). The system log of the hung process shows the
launch warm-up loading the Whisper model (MIL mmaps of encoder and the
1.27 GB decoder at 18:41:42–49) and, at the STOP 3 min later, a *second*
load of the same model starting (mel model mmap at 18:44:59) and never
progressing; same pattern after the restart (load 18:49:15, STOP 18:49:23,
second load 18:49:23). `WhisperKitProvider` is an actor; while the warm-up
awaited `WhisperKit(config)`, `prepare()` from the final pass re-entered,
found no pipeline and started another load. The live final pass awaited
that without any time limit. The CoreML cache entry of the decoder was
rewritten at 18:50, i.e. the model was being re-specialized, which takes
minutes (why the cache was invalid is not known).

### Fix
- `WhisperKitProvider`: one load at a time; concurrent callers wait for the
  load in progress. Load start/end/failure go to the file log
  (`WHISPER model …: loading / loaded in N s`).
- Live final pass bounded by `withDeadline` (20 s + a tenth of the
  recording): on timeout the live text stays, overlay "Correction failed —
  live text kept", phase back to idle. The recognizer finalize is bounded
  (3 s) too. While the model loads, the overlay says "Loading model…".
- `withDeadline` returns even when the work ignores cancellation (a task
  group would wait for it).

### Verification
Harness with the real WhisperKit model in a fresh process (cold load, as
after an install), warm-up started at launch, dictation (5.5 s) after 3 s:
main (3a44b48) `HANG: finish did not return within 90 s`; fix: second caller
logs "waiting for the load in progress", the pass misses its 20 s deadline,
`FINISHED after 21.8 s` with the live text.

## 2026-11-24 — Hotkey dictation transcribes but never pastes

### Issue
After Esc-fix test runs, every hotkey dictation logged `TRANSCRIBED chars=…`
but no `INSERT …`: nothing reached the text field or the clipboard.

### Root cause
Not the Esc tap. A test started a recording over the control socket
(`{"cmd":"start"}` sets `deliveryMode = .socket`) and cancelled it with Esc
without a socket `stop`. Only `stop` reset the mode, so it stayed `.socket`,
and `runTranscription` skips `TextInserter.insert` for socket delivery —
silently. Known as a `shortcut:` note in `ControlSocketServer` ("a client that
starts and never stops leaves socket delivery on"); main has the same defect.

### Fix
- `startDictation(delivery:)`: every recording that actually starts sets the
  delivery mode (socket `.socket`, hotkey/menu `.hotkey`), so a stale socket
  recording can no longer switch off pasting.
- `START … delivery=…` and `-> socket delivery: … not pasted` are logged.

### Note
`ESC tap: disabled by system (user input)` after each STOP was the tap's echo
of its own disable, harmless; it is no longer logged unless the tap is still
needed.

## 2026-11-24 — Esc cancels the recording and also aborts the agent in front

### Issue
Esc during a recording cancelled it, but the same press reached the frontmost
app. In a terminal or agent chat with a running agent, that aborted the agent.

### Root cause
Esc was watched with `NSEvent.addGlobalMonitorForEvents`. Global monitors only
observe; they cannot consume an event. Reproduced on main (290be4d): a key
reader in Terminal logged `\x1b` for the Esc pressed during a recording.

### Fix
- `EscapeKeyTap`: an active `CGEventTap` (session level, head insert) enabled
  only while recording. It swallows the Esc key-down, its auto-repeats and
  its key-up; ⌘/⌥/⌃+Esc pass (Force Quit). Rules live in `EscapeKeyFilter`
  (unit-tested).
- The tap runs on its own thread: `captureEngine.start` can block the main
  actor for seconds, and a tap on a blocked run loop lags every keystroke.
- Without Accessibility the tap cannot be created; the overlay shows
  "Esc cancel off — grant Accessibility" instead of "Listening".

### Verification
A listen-only tap appended after ours logged which Esc events still reach
apps: the press outside the recording and both presses after it passed, the
press during the recording did not (`ESC swallowed during recording`,
`CANCEL recording discarded` in the file log).

### Limit
Secure Keyboard Entry hides keys from every event tap: there Esc reaches the
app and does not cancel (same as before).

## 2026-10-14 — Overlay "blur" setting only darkens, never blurs

### Issue
The overlay blur slider looked exactly like the opacity slider: the window behind
the overlay got darker, but its text stayed perfectly sharp.

### Root cause
The blur was an `NSVisualEffectView` (`.hudWindow`, `.behindWindow`) whose
`alphaValue` the slider set. A side-by-side test panel on the real screen showed:
- alpha 1.0: fully opaque dark grey — the HUD material's own tint hides everything;
- alpha 0.5: no blur at all, background text sharp, only darkened.

So `alphaValue < 1` turns the backdrop blur off and only fades the tint.
`NSVisualEffectView` and SwiftUI `Material` expose no blur radius either.

### Fix
- Blur now comes from the private SkyLight call
  `CGSSetWindowBackgroundBlurRadius` (the one iTerm2 uses), applied to the
  overlay panel in `OverlayPanelController.show()` and live while the slider
  moves. Same test: a real blur, rounded corners intact, no tint.
- Setting is now `overlayBlurRadius` (0–40 pt, default 20); opacity stays a
  separate navy tint (`overlayOpacity`).
- A failing call is logged (`OVERLAY blur radius … failed`) in the file log.

### Risk
Private API: may change in a future macOS. Acceptable because the app is not
sandboxed and not distributed via the App Store. If it breaks, the overlay
falls back to tint only.

## 2026-10-02 — "The audio engine failed to start … avfaudio error 35"

### Issue
Dictation intermittently failed with the notification
`The audio engine failed to start: The operation couldn't be completed.
(com.apple.coreaudio.avfaudio error 35.)`. It had worked the day before.

### Root cause
External, not a code regression: the audio path (`AudioCaptureEngine`) was
unchanged. The file log showed `AVAudioEngine.start()` on the pinned Elgato
Wave:3 blocking for 7–10 s between 18:16 and 18:44 local time, then either
throwing error 35 or starting late. Before that window, every start took under
1 s. Shortly afterwards a standalone script that pinned the Wave:3 the same way
started in 0.1–0.5 s six times in a row. This was a transient HAL/device
stall. What caused it can't be reconstructed afterwards. Ruled out: the
Wave Link app (not installed, only its HAL driver is), hog mode (none), and
another process holding input (none at check time).

A side effect *was* an app defect: `start()` blocks the main actor, so the
push-to-talk key-up only arrived after the 7 s stall. That produced a 0-sample
recording, which was discarded silently as an "accidental tap".

### Fix
- `engineStartFailed` is reported as "<device> did not start (N s). Replug it
  or pick another microphone in Settings." instead of the raw CoreAudio text.
- Start duration is logged. If a recording is too short *and* the start took
  ≥ 2 s, the user gets an error instead of a silent discard.
- Not done: moving `start()` off the main actor. That is a larger change. Do it
  if the stall comes back.

### If it recurs
Replug the Wave:3, or run `sudo killall coreaudiod`. Then check the log for
`start took`.

## 2026-08-24 — Dictation records silence: no waveform, no text

### Issue
Recording produced neither a visible waveform animation nor any inserted or
copied text, although the hotkey, the microphone selection and the microphone
itself appeared fine.

### Root cause
Two layers, found by logging every stage boundary into
`~/Library/Logs/WhisperStorm.log`:

```
HOTKEY down held=524288 expected=524288
  -> accepted, mode=pushToTalk
START requested, phase=idle
  -> recording (device=default)     <-- not the selected microphone
STOP samples=35108 duration=2.19s
TRANSCRIPTION FAILED: No speech was recognized.
```

The hotkey, the push-to-talk flow and audio capture all worked. But
`resolveCaptureDeviceID()` could not resolve the stored microphone UID
(`AppleUSBAudioEngine:Elgato Systems:Elgato Wave:3:…`) — the Elgato was not
connected (`ioreg -p IOUSB` listed no USB devices at all; only Elgato's
*virtual* Wave Link driver inputs were still registered, with Wave Link itself
not running). So capture silently fell back to the system default input, the
built-in MacBook microphone, which delivered silence.

Both symptoms follow from that: a silent buffer keeps the waveform flat (it
looks like "no animation"), and WhisperKit turns silence into
"No speech was recognized" — so nothing is ever inserted or copied.

The fallback was effectively invisible: it only posted a user notification,
which is easy to miss, and the overlay kept claiming "Listening".

### Ruled out along the way
- `panel.contentView = nil` in the overlay's fade-out (from the 2026-07-06 CPU
  fix) was *not* the cause. A standalone AppKit test confirmed NSWindow really
  reports `contentView == nil` afterwards, so the lazy re-attach in `show()`
  works.
- The `heldModifiersMatchShortcut()` guard was *not* the cause: the log shows
  `held=524288 expected=524288`, i.e. the hotkey is accepted.

### Fix
- `resolveCaptureDevice()` (renamed from `resolveCaptureDeviceID`) now also
  sets `AppState.captureNotice`, which the overlay shows in red during
  `.recording` instead of "Listening — esc to cancel". Falling back to another
  input device is never silent again.
- `stopDictation()` measures the peak amplitude and refuses to transcribe a
  silent buffer, reporting `No audio from <device name>. Check the microphone
  and its input level.` instead of the model's useless "No speech was
  recognized".
- The file log now covers the whole path (hotkey accept/ignore with the actual
  modifier flags, recording device, sample count, duration, peak, transcript
  length, failures), not just insertion.

### Note for the future
A USB microphone's CoreAudio UID is not stable — it encodes the USB location,
and vendor software (Elgato Wave Link) replaces the raw device with virtual
inputs of its own. A stored UID can therefore stop matching without the user
changing anything.

## 2026-07-06 — High idle CPU after first dictation (12–30 %)

### Issue
After using WhisperStorm once, the process kept burning 12–30 % CPU while
idle, even though nothing was being recorded.

### Root cause
`sample` on the live process showed all the time going into
QuartzCore/RenderBox display on the main thread — i.e. the waveform. The
overlay's `TimelineView(.animation)` drives the `Canvas` at display refresh
rate. When the panel was hidden with `orderOut(nil)`, the `NSHostingView` and
its SwiftUI hierarchy stayed alive, so the TimelineView kept ticking and the
Canvas kept re-rendering ~60 fps forever — invisibly. The first dictation
created the panel; from then on it rendered nonstop.

### Fix
- `OverlayView`: `TimelineView(.animation(paused: state.phase == .idle))`
  pauses the timeline whenever the overlay is at rest (defence in depth).
- `OverlayPanelController`: the SwiftUI content view is now attached lazily in
  `show()` and **torn down** (`panel.contentView = nil`) after the fade-out
  completes in the idle state, so no view hierarchy — and no
  animation/rendering — exists while idle. It is rebuilt on the next show().

### Verification
Added a temporary env-gated overlay self-test that runs the exact
recording→transcribing→success→idle cycle without audio, then removed it after
measuring. Results on the real Release app:
- CPU **during** the active overlay: ~65 % (animation runs, as intended).
- CPU **idle after** the cycle: **0.0 %** across repeated samples (was 12–30 %).


## 2026-07-04 — Insertion STILL fails after re-granting Accessibility

### Issue
User re-granted Accessibility, but direct insertion into the active app still
did nothing (clipboard kept working).

### Investigation
Ruled out causes empirically:
- **Secure Keyboard Entry**: `IsSecureEventInputEnabled()` == false → not the
  blocker (the ioreg `kCGSSessionSecureInputPID=651`/loginwindow was a stale
  baseline, not active secure input).
- **Unified log unreadable**: os.Logger output from the app could not be read
  back reliably → added a plain-file log so failures are observable.
- **Signature instability = root cause**: ad-hoc signing (`CODE_SIGN_IDENTITY: -`)
  gives the app a fresh code hash every build. macOS TCC binds the
  Accessibility grant to the signature, so the user's re-grant applied to the
  *previous* build's identity; the running binary was still untrusted and
  `CGEvent.post` was silently dropped.

### Fix
- **Stable self-signed identity** `WhisperStorm Dev`: `scripts/setup-signing.sh`
  creates it in a dedicated keychain; `project.yml` now signs with it
  (`CODE_SIGN_IDENTITY` + `OTHER_CODE_SIGN_FLAGS --keychain …`). Verified the
  Release build is signed with `Authority=WhisperStorm Dev`. The grant now
  persists across rebuilds. (codesign works despite the cert being
  self-signed/untrusted in the trust store — expected for local dev.)
- **File logging** (`FileLog` → `~/Library/Logs/WhisperStorm.log`):
  `TextInserter.insert` records trusted state, Secure Input, frontmost app and
  focus on every attempt.
- **Secure Input guard**: explicit clipboard-only outcome + notification when
  Secure Keyboard Entry is active.
- **CGEvent source** switched to `.privateState` so a still-held Push-to-Talk
  modifier can't corrupt the synthesized Cmd flag.
- **Clean re-grant**: ran `tccutil reset Accessibility/Microphone
  de.martinilabs.WhisperStorm` to drop the stale ad-hoc-bound grants so the
  signed build prompts fresh.

### Verification
- Release build signed with the stable identity (confirmed via `codesign -dvv`).
- Secure Input confirmed off; CGEvent recipe is standard.
- Final paste confirmation needs the user's one-time Accessibility grant
  against the new signature (TCC cannot be scripted). The file log will show
  `trusted=true … posted Cmd+V ok` once granted.


## 2026-07-04 — Paste into focused app doesn't work (clipboard OK)

### Issue
After the transcription fix, dictation produced correct text in the
clipboard, but the automatic Cmd+V insertion into the frontmost app did
nothing.

### Root cause
macOS ties the Accessibility (TCC) grant to the app's code signature. The
project uses **ad-hoc signing**, so every rebuild yields a new signature and
silently invalidates the existing Accessibility grant. Without that trust,
`CGEvent.post` drops synthesized keystrokes **without any error** (verified
empirically with a standalone CLI: `AXIsProcessTrusted() == false` → posted
Cmd+V/Cmd+S have no effect, AX queries fail with kAXErrorAPIDisabled). The app
correctly fell back to clipboard-only, but the only hint was a generic
notification.

### Fix
- `TextInserter`: distinct outcome flag when Accessibility is missing;
  focused-element check is now lenient (pastes on inconclusive AX answers,
  skips only on a definitive "no focus"); paste diagnostics logged at
  persistent levels with `privacy: .public`.
- `DictationCoordinator`: dedicated notification when insertion failed due to
  missing Accessibility, with the exact re-grant steps (remove entry with −,
  re-add, enable).
- `AppDelegate`: launch check — if onboarding is done but Accessibility is
  not trusted, notify immediately instead of failing silently later.
- README: new section "After every rebuild: re-grant permissions" plus an
  optional recipe for a stable self-signed signing identity.

### Verification
- Standalone CLI reproduced the silent-drop behavior without AX trust
  (mechanism confirmed as the failure point).
- App rebuilt and relaunched; launch check fired the "Text insertion
  disabled" notification as designed. Final paste verification requires the
  user to re-grant Accessibility once (cannot be scripted — TCC by design).


## 2026-07-04 — "Transcribing…" hangs forever on first dictation

### Issue
First dictation with Large v3 Turbo appeared to hang: overlay showed
"Transcribing…" indefinitely. Model was fully downloaded and active.

### Root cause
Not a hang: the first load of a WhisperKit model triggers **CoreML/ANE
specialization** (ANECompilerService compiles the 1.6 GB model for the local
chip — confirmed at ~97 % CPU while the app "hung"). This one-time step takes
several minutes for large models. Two product gaps turned that into a
perceived freeze:

1. The background warm-up only ran when a model finished **downloading while
   already active**. Downloading Large v3 Turbo while "Small" was active and
   then clicking **Use** never warmed it up, so the first dictation paid the
   full specialization cost.
2. The overlay showed the generic "Transcribing…" label during model loading,
   with no hint that a one-time multi-minute optimization was running.

### Fix
- `DictationCoordinator.setUpModelWarmUp()`: warm-up now triggers on app
  launch, on model activation (settings change via Combine sink), on provider
  switch to WhisperKit, and still after downloads.
- `TranscriptionProvider.prepare()` (new protocol method, default no-op) split
  from `transcribe()`; `WhisperKitProvider.isReady` exposes load state. The
  coordinator shows "Preparing model — one-time, can take minutes…" in the
  overlay while `prepare()` runs.
- Model settings tab shows an "Optimizing…" spinner on the affected model row
  (`WhisperModelManager.preparingVariant`) plus an explanatory footnote.
- Key transcription logs bumped from `.info` to `.notice` so they persist in
  the unified log for diagnosis.

### Verification
- CLI harness (`$CLAUDE_JOB_DIR/tmp/stormtest`) using the exact app
  configuration transcribed a German `say`-generated sample against the same
  model folder — this also completes the system-wide ANE specialization cache,
  so subsequent app loads are fast.
- App rebuilt, relaunched; launch-time warm-up confirmed via unified log.

### Note
Rebuilding changes the ad-hoc signature: macOS re-prompts for Microphone and
Accessibility must be toggled off/on again in System Settings.


## 2026-10-20 — Phantom text from room noise after MAGOS dictation, gaps in the mic signal

### Issue
After clicking "Spracheingabe" in MAGOS, WhisperStorm inserted sentences nobody
had said (German text, "Thank you.", "you", Japanese "thanks for watching") while
the room was only air-conditioning noise. The menu bar icon also looked like it
flickered while recording.

### Root cause
1. The MAGOS web app (Safari web app, WebKit GPU process) calls
   `getUserMedia({ audio: true })`. With default constraints macOS opens a
   voice-processing audio unit (`VPAUAggregateAudioDevice`, visible in
   `pmset -g assertions`) and it stayed open for over an hour. It distorted the
   microphone for all other apps: the recorded WAV had ~0.5 s of digital zeros
   every ~0.7 s (4 gaps in 3 s).
2. Whisper turns noise into text. With language "auto" it detects languages
   nobody dictates in (Japanese) and emits stock phrases ("*clap*",
   "Thank you.", "ご視聴ありがとうございました").
3. The menu bar icon had a repeating `variableColor` symbol effect while
   recording; that was the on/off.

### Fix
- MAGOS (`frontend/src/lib/useDiktat.ts`): `getUserMedia` with
  `echoCancellation`, `noiseSuppression`, `autoGainControl` all `false`, so no
  voice-processing unit stays open.
- `WhisperKitProvider`: with language "auto" only German and English results
  count; noise annotations (`*clap*`, `[Music]`), bare punctuation and a short
  phrase list ("you", "thank you", "thanks for watching", …) are dropped.
- `AppState` / `WhisperStormApp`: static `mic.fill` while recording, no symbol
  effect.
- Tried and removed: a gate on speech-level 100 ms windows. Synthetic German
  speech with a −18 dBFS peak had 0 of 68 windows above −40 dBFS and would have
  been dropped, while the air-conditioning noise passed it anyway.

### Verification
- Killed the stuck WebKit GPU process: VPAU assertion gone, new recordings have
  no zero gaps.
- 10 live runs against the room noise: no text inserted.
- `say` speech (de, en, also at −18 dBFS peak) fed through the production
  pipeline transcribed word for word. `say` does not reach the mic, so live
  speech was confirmed by the user.
- 12 menu bar screenshots while recording: icon pixel-identical from frame 2 on.

### Note
Diagnose with the dumped `~/Library/Logs/WhisperStorm-last-recording.wav` (zero
runs) and `pmset -g assertions | grep VPAU` (which process holds the unit).
Remaining limit: noise that Whisper turns into a plausible German/English
sentence is not filtered; a loud voice near the mic is indistinguishable from
speech.
