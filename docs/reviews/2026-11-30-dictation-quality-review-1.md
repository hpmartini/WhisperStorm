# Review: fix/dictation-quality (c9e072a) gegen 1c379bd
Vertrag: `briefings/2026-11-30-whisperstorm-diktatqualitaet.md` · Diff: `/tmp/ws-bench/review.diff` · Worktree `~/REPOS/apps/WhisperStorm-q`

## Akzeptanzkriterien

| AC | erfüllt? | Nachweis (Befehl, Ergebnis) |
| --- | --- | --- |
| AC-1 | **nein** (teilweise) | Korpus: 26 Diktate, 22 davon in 5–90 s (`afinfo`: d01 3.8 s, d02 3.8 s, d21 1.2 s, d22 2.0 s außerhalb), Referenztexte und Fachbegriffe vorhanden. `run.sh` und `score.py` liefern WER und Randverlust, **aber nur für emulierte Endtext-Schritte** (`main.swift` Modi baseline/chunked/current), nicht je App-Build. Der aktuelle Build ist darin **nicht rot** (current 5.8 %, 0 Verluste). Die Strecke ins Feld misst nur `realpath.sh`, und das lief nie: `/tmp/ws-bench/bin` existiert nicht, `results.tsv` hat keine Zeilen `*-field`/`*-clipboard`, und im App-Log steht „Hue Sync“ nur einmal (24.11.). `WhisperStorm-2026-11-24-1442.app` wurde also nie als Build gemessen. |
| AC-2 | weitgehend | TASK.md:5-39 hat einen Befund je Hypothese (Endtext, Timeout, Feldstrecke, Start). Logprüfung (`grep` auf `~/Library/Logs/WhisperStorm.log`): 0× `LIVE final pass missed`, 313× `LIVE field correct`, Sperren cursorMoved 14 / focusChanged 10 / userInput 24, `delivery=clipboardOnly` 35 von 248, über das ganze Log. Das passt zu den 133-Diktat-Zahlen als Teilmenge; das genaue Zeitfenster habe ich nicht nachgezählt. **Lücke:** Zweimal fiel der Endtext lautlos auf den Livetext zurück (`LIVE final pass gave no text: keeping the live text`, 2026-11-24T21:11:49Z und 2026-11-26T19:04:05Z); TASK.md erwähnt das nicht. Den Start-Befund (186 ms) gibt es nur als Text, ohne Logauszug. |
| AC-3 | Nachweis fehlt | Der Code macht es plausibel: Die Aufnahme startet zuerst, der Endtext ist ein einziger Durchlauf über alles. Der Bench zeigt `current`: 0/26 mit Randverlust, aber das ist der Endtext-Schritt auf beschnittenen WAVs, ohne Aufnahmestart und -ende. Der neue Build lief nie: Das Log enthält keine Zeile `TRANSCRIBED chars=… seconds=…`, die nur er schreibt. Ein Lauf von `realpath.sh` mit dem neuen Build fehlt. |
| AC-4 | plausibel, Nachweis teilweise | Emuliert: current 87/1497 = 5.8 % gegenüber baseline 103/1497 = 6.9 % (`summary.txt`). Gemessen wurde nicht der Baseline-Build `…-1442.app`, sondern eine Emulation. Der Bench nutzt `Vocabulary.defaultText`, Hapes `vocabulary.txt` hat drei Einträge mehr (Skill, Scle→Skill, Margos→MAGOS). Nur synthetische Stimmen; laut Annahme hätte Hape um 10 Testsätze gebeten werden sollen, weil die Synthese den Fehler im Endtext nicht zeigte. |
| AC-5 | Nachweis fehlt | Code: `TextInserter.insert` legt einmal in die Zwischenablage und sendet dann Cmd+V, also ist der Text identisch. Beim Timeout kommt eine sichtbare Fehlermeldung, kein stiller Rückfall (`DictationCoordinator.swift:376-380, 411-421`). Es gab keinen echten Lauf in TextEdit und Terminal und keinen Logauszug. |
| AC-6 | offen | Selbst ausgeführt: `xcodebuild test … -derivedDataPath /tmp/ws-review-dd` → **TEST SUCCEEDED, 46 Tests, 0 Fehler**; `swift test --package-path Packages/WhisperStormTranscription --scratch-path /tmp/ws-review-spm` → **14 Tests, 0 Fehler**; App-Build Debug → BUILD SUCCEEDED, keine Warnungen in DictationCoordinator/LivePreview/EscapeKeyTap/Deadline. Kein PR, kein Merge, keine Installation, kein Codex-Review. |

## Funde

### blocker
Keine.

### major
- **AC-1 Nachweis fehlt / nicht rot**: `scripts/dictation-bench/main.swift:7-12` emuliert Modi statt Builds zu messen. Den gemeldeten Fehler (Feld ≠ Zwischenablage, verstümmelter Text) kann der Bench dadurch prinzipiell nicht zeigen. Die Vorher-Messung, die das zeigen könnte (`realpath.sh` mit dem aktuellen Build und mit `WhisperStorm-2026-11-24-1442.app`), fehlt.
- **AC-3/AC-5 Nachweis fehlt**: Es gibt keine Messung des neuen Builds über den echten Aufnahmepfad und keinen Lauf in TextEdit und Terminal (`scripts/dictation-bench/realpath.sh` nie gelaufen, siehe oben). Verluste am Start und Ende, also Aufnahmebeginn und Loslassen, misst nur dieser Pfad.
- **AC-6 offen**: PR, Codex-Review, Merge und Installation stehen aus. Die Tests sind grün.

### minor
- `Sources/App/DictationCoordinator.swift:370`: **`provider.prepare()` ist jetzt ohne Zeitgrenze.** Im Live-Modus von main lag `prepare()` innerhalb von `withDeadline` (`transcribeWhole`). Das war der Fix für den Hänger vom 2026-11-25. Jetzt gilt die Frist erst nach dem Laden (SPEC.md:71). Hängt ein Modell-Load (Neu-Spezialisierung, 11-25: „never progressing“), bleibt die App in `transcribing`, Esc greift nicht (`cancelDictation` prüft `.recording`), und jeder neue Start wird ignoriert. Das ist sichtbar („Loading model…“), aber ohne Ausweg. Vorschlag: großzügige Obergrenze auch für `prepare()` und/oder Esc in `transcribing` erlauben.
- `Sources/App/DictationCoordinator.swift:374-380`: **Die Frist gilt jetzt für jeden Durchlauf**, auch ohne Vorschau und auch per Socket (pickyNotes). Vorher wartete der klassische Pfad unbegrenzt. Nach Fristablauf wird `work.cancel()` aufgerufen und ein spätes Ergebnis verworfen. Ohne Vorschau oder per Socket ist das Diktat dann ganz verloren. Ein kalt ladender OpenAI-kompatibler Server kann 20 s überschreiten. Außerdem bleibt der WhisperKit-Actor eventuell belegt, und das nächste Diktat stellt sich dahinter an. Vorschlag: Das späte Ergebnis noch in die Zwischenablage legen und benachrichtigen.
- `SPEC.md:79` / `Sources/App/DictationCoordinator.swift:254-258`: Die Behauptung „the preview … gets the audio recorded until then“ stimmt nicht. `AudioCaptureEngine` nimmt Puffer ab dem ersten Callback an (`AudioCaptureEngine.swift:121`), `previewSlot` wird aber erst nach dem `await` auf dem Main-Actor gesetzt. Diese Samples fehlen der Vorschau; Whisper hat sie. Das betrifft nur die Vorschau: Entweder den Feeder vor `captureEngine.start` setzen oder die SPEC korrigieren.
- `TASK.md:17-18`: Der AC-2-Befund „Timeout fallback is not it“ verschweigt die zwei stillen Livetext-Rückfälle über einen leeren Endpass (Log 24.11. und 26.11.).
- `scripts/dictation-bench/realpath.sh:60,68-75` (Eingriff in fremde Apps): Die App im Vordergrund wird nur vor jedem Diktat geprüft. Wechselt der Fokus während `play` (bis 80 s) oder der 30-s-Wartezeit, fügt WhisperStorm den Korpustext per Cmd+V in die dann vordere App ein. `clear_field` schickt Ctrl+U über System Events an die vordere App, nicht an das Ziel; in einem Agent-Terminal löscht das die Eingabezeile. Vorschlag: Ctrl+U per `tell application "Terminal"` adressieren und den Fokus direkt vor `clear_field` und nach `play` erneut prüfen.
- `scripts/dictation-bench/play.swift:43-48`: ⌥ und Space werden mit HID-Systemzustand gedrückt gehalten, ohne Zeitgrenze. Endet die Wiedergabe nie (Gerät weg: `done.wait()`) oder wird der Prozess dazwischen beendet, bleibt ⌥ systemweit logisch gedrückt und WhisperStorm nimmt weiter auf. `restore()` (`realpath.sh:30-43`) sendet keine Key-ups.
- `scripts/dictation-bench/realpath.sh:24,46`: Der Abbruch greift nur bei `*recording*`. Ein laufendes `transcribing` oder ein Start in Hapes Instanz wird durch `quit_ws` (mit `pkill`-Fallback, Zeile 20) beendet, und das Diktat ist verloren.
- `scripts/dictation-bench/realpath.sh:13-14`: Das Standard-`BENCH_BIN` liegt im weltbeschreibbaren `/tmp`. Vorhandene Binaries werden ungeprüft ausgeführt (das Terminal hat Accessibility), und Compile-Fehler werden verschluckt. Fehlt dadurch `clip`, scheitert der Restore der Zwischenablage (`clip.swift:7,10` `try!`).
- `scripts/dictation-bench/realpath.sh:33`: `restore` öffnet immer `/Applications/WhisperStorm.app`, auch wenn vorher eine andere Build-Instanz oder gar keine lief.

### nit
- `scripts/dictation-bench/realpath.sh:41`: `$FRONT` steht ungequotet im AppleScript-String (Injection über Prozessnamen; nur lokal).
- `realpath.sh:70` und die Diktate selbst erzeugen Einträge in Clipboard-History-Apps; `clip restore` holt die nicht zurück.
- `Sources/App/LivePreview.swift:86-95`: Ohne `liveLocale` (erste Aufnahme während `prepareLiveLocale`) puffert der Feeder bis 60 s Backlog, den niemand abholt.
- `Sources/App/DictationCoordinator.swift:411-421`: Nach dem Timeout bleibt `state.lastTranscript` auf dem vorherigen Diktat; „Copy last transcript“ liefert dann alten Text.
- `SpeechChunker` und `LiveText.replace` braucht die App nicht mehr (nur Bench und Tests).

## Geprüft ohne Fund
- **Fremde Felder während der Aufnahme**: `LiveFieldTyper`, `FieldSync`, `ClipboardMirror` und die Input-Überwachung sind entfernt. `grep` nach `CGEvent(keyboard`/`.post(tap` in Sources findet nur `TextInserter.swift:124-131` (einmal Cmd+V nach der Transkription). Der Esc-Tap lauscht nur noch auf keyDown/keyUp (keine Mausklicks mehr) und schluckt ausschließlich Esc. Die Zwischenablage bleibt während der Aufnahme unberührt.
- **Start, Stopp, Abbruch, Push-to-Talk, Geräte**: Alle Ausstiege (zu kurz, still, Esc, Gerätefehler bei `handleDeviceListChange`/`handleAudioConfigurationChange`) rufen `stopPreview()` und `keyTap.disarm()`. Ein Fehlschlag beim Aufnahmestart startet keine Vorschau. `stopAfterStart` funktioniert weiter. Die PTT-Logik ist unverändert. Socket-Aufnahmen bekommen keine Vorschau (`startPreview` prüft `deliveryMode == .hotkey`).
- **Nebenläufigkeit**: `transcribe` läuft `nonisolated` außerhalb des Main-Actors. Ein Recognizer, der nach `stop()` startet, wird abgebrochen (Prüfung auf `stopped`, oder `self` ist schon freigegeben und der else-Zweig bricht ab). `LiveFeeder.stop` ist jetzt async: Danach eingereihte Feeds verwirft der `stopped`-Check, der Slot wird vorher unter dem Lock geleert. `withDeadline` und `ResumeOnce` sind unverändert.
- Der Bench nutzt `languageCode: nil` und das passt zu Hapes Einstellung (`transcriptionLanguage` nicht gesetzt, also `.auto`). Das Modell ist dasselbe (large-v3 turbo). Der PTT-Shortcut ⌥Space passt zu `play.swift`.

## Nicht geprüft
- Kein Lauf von `realpath.sh` und keine Live-Aufnahme: Der Lauf übernimmt Fokus und Mikrofon-Einstellung und beendet Hapes laufende App, deshalb nur im vereinbarten Fenster.
- Die genaue Abgrenzung „133 Diktate seit Installation“ in TASK.md: Meine Zählung läuft über das ganze Log.
