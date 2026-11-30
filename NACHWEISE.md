# Nachweise – Ziel-Vertrag „WhisperStorm – Diktatqualität wiederherstellen“ (2026-11-30)

Vertrag: `briefings/2026-11-30-whisperstorm-diktatqualitaet.md` · Branch `fix/dictation-quality` · Handoff: `~/MAGOS/system/runs/handoff/whisperstorm-diktatqualitaet.md`
Messwerkzeug: `scripts/dictation-bench/` (Korpus `corpus.txt` + Pausen `corpus-pauses.txt`, `run.sh`/`main.swift` Endtext-Schritt je Build mit echtem Modell large-v3 turbo, `realpath.sh` Echtlauf über die App, `score.py`).

## Nachweise

| ID | Befehl oder Artefakt | Ergebnis |
| --- | --- | --- |
| AC-1 | `scripts/dictation-bench/run.sh <dir> baseline chunked current rules padded`; `results/2026-11-30-component.md`, `results/2026-11-30-hape-real-1442-to-12.tsv` | Korpus 34 Diktate (26 + 8 mit Denkpausen; 30 davon 5–80 s), Referenztexte, Fachbegriffe. Endtext-Schritt je Build: baseline (1442) 6.9 %, #7–#9 (Abschnitte) 14.6 % + 32 Wörter Endverlust, #11/#12 mit Prompt: p04 verliert Anfangswort. Rot auf echter Audioaufnahme Hapes (15:25:44Z): #11/#12-Livepfad liefert „Glossar: BÖ bzw. …“, „Glossar: I'll be back“, fehlende Wörter. Teil offen: Echtlauf der App-Builds ins Feld (`realpath.sh`) braucht Hapes Zeitfenster |
| AC-2 | `TASK.md` 2026-11-30, Handoff „AC-2 Hypothesen“ | belegt je Hypothese: Feldstrecke (22/133 Diktate Feld = Vorschau, 219 Rücktaste-Korrekturen, Sperre durch Logi Options+ PID 1595), Vokabel-Prompt in kurzen/stillen Fenstern (reproduziert auf Hapes Audio), Abschnittsgrenzen #7–#9, Start-Puffer (Aufnahme erst nach Session-Aufbau), Timeout-Rückfall widerlegt (0/133), 2 stille Livetext-Rückfälle (24./26.11.) |
| AC-3 | `results/2026-11-30-head-aaf8063.md` (gemessen an HEAD aaf8063; neuer Endtext-Schritt = `rules`) | 0 von 34 Diktaten mit fehlenden Wörtern an Anfang oder Ende (Endtext-Schritt); reine Rauschclips n01–n04 ergeben leeren Text. Echtlauf über Mikrofon offen (Fenster) |
| AC-3 | `results/2026-11-30-head-aaf8063.md` (gemessen an HEAD aaf8063; neuer Endtext-Schritt = `rules`) | 0 von 34 synthetischen Diktaten (macOS-Stimmen, `say`) mit fehlenden Wörtern an Anfang oder Ende (Endtext-Schritt); reine Rauschclips n01–n04 ergeben leeren Text. Echtlauf über Mikrofon offen (Fenster) |
| AC-4 | `results/2026-11-30-head-aaf8063.md` vs. baseline | neu 116/1648 = 7.0 % = baseline 116/1648 = 7.0 % (≤ erfüllt, wortgleich). „baseline“ = Endtext-Schritt der Baseline (ganzer Lauf ohne Prompt) mit heutigem Decoder nachgebildet, nicht das 1442-App-Bundle; Messung des echten 1442-Bundles per `realpath.sh` offen wie AC-5; #12 mit Prompt 5.8 %, aber mit Anfangsverlust und Prompt-Lecks, daher verworfen |
| AC-5 | Code: ein Whisper-Lauf, `TextInserter.insert` (Zwischenablage + einmal Cmd+V), kein Tippen während der Aufnahme, Zeitüberschreitung = sichtbarer Fehler | AC-5 offen: echter Lauf in TextEdit und Terminal braucht Hapes Zeitfenster (`realpath.sh` bereit) |
| AC-6 | `xcodebuild test` 45/45 grün, `swift test` 19/19 grün; PR, Merge, Install | AC-6 offen: PR/Merge/Install erst nach Echtlauf (AC-5) |

Review: `docs/reviews/2026-11-30-dictation-quality-review-1.md` (Reviewer-Agent, Codex: 0 blocker, 3 major = fehlende Echtlauf-Nachweise, minors behoben in 195c5c1). Konfidenz-Gate für „Thank you“ gemessen und verworfen (WhisperKit meldet no_speech 0.00 / logprob ≈ −0.15 auch auf reinem Rauschen); stattdessen c246717-Regel (ganzes Ergebnis) beibehalten, Lücke dokumentiert.

Delegation: Doku-Update an omp-task-Worker (MiniMax) | abgebrochen, weil Kontingent erschöpft (429), selbst erledigt; Review an Reviewer-Agent (Codex) erledigt.

## Stand (Turn-Limit erreicht)
- Erledigt: AC-2; AC-1/AC-3/AC-4 auf Ebene Endtext-Schritt mit echtem Modell und Hapes echter Aufnahme.
- Offen: Echtlauf über die App (AC-1 Teil, AC-3 Teil, AC-5), danach PR/Codex-Review/Merge/Install (AC-6). Blockiert durch fehlendes Zeitfenster mit Hape; Skript `scripts/dictation-bench/realpath.sh` und `/tmp/ws-bench/window-run.sh` bereit.
- Bekannte Lücke: ein Diktat, das nur aus gesprochenem „Thank you.“ besteht, wird verworfen (wie seit c246717); Ersatz: Energie-Gate je Segment.
