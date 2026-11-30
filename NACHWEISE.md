# Nachweise – Ziel-Vertrag „WhisperStorm – Diktatqualität wiederherstellen“ (2026-11-30)

Vertrag: `briefings/2026-11-30-whisperstorm-diktatqualitaet.md` · Branch `fix/dictation-quality` · Handoff: `~/MAGOS/system/runs/handoff/whisperstorm-diktatqualitaet.md`

## Nachweise

| ID | Befehl oder Artefakt | Ergebnis |
| --- | --- | --- |
| AC-1 | `scripts/dictation-bench/run.sh /tmp/ws-bench baseline chunked current rules padded` (Korpus `scripts/dictation-bench/corpus.txt`, 26 Diktate, 22 davon 5–80 s); Ausgabe `scripts/dictation-bench/results/2026-11-30-component.md` | Endtext-Logik je Build mit echtem Modell: baseline 6.9 %, chunked (#7–#9) 14.6 % + 32 Wörter Endverlust, current (#12) 5.8 %. Echtlauf über die App-Builds (`realpath.sh`): offen, siehe unten |
| AC-2 | `TASK.md` Abschnitt 2026-11-30, Handoff-Tabelle „AC-2 Hypothesen“ | je Hypothese Log-/Messbefund: Timeout-Rückfall widerlegt (0/133), Abschnittsgrenzen bestätigt für #7–#9, Prompt widerlegt (hilft), Feldstrecke bestätigt (22/133 Feld = Vorschau), Start-Puffer bestätigt (Code + AX-Latenz bis 186 ms) |
| AC-3 | `realpath.sh` mit neuem Build | offen |
| AC-4 | `scripts/dictation-bench/results/2026-11-30-component.md` | current/new Endtext 87/1497 = 5.8 % ≤ baseline 103/1497 = 6.9 % (Komponente); Echtlauf offen |
| AC-5 | `realpath.sh` TextEdit + Terminal mit neuem Build | offen |
| AC-6 | PR, Tests, Install | Tests: `xcodebuild test` 46/46, `swift test` 14/14 grün; PR/Merge/Install offen |

Review: `docs/reviews/2026-11-30-dictation-quality-review-1.md` (Codex-Reviewer, 0 blocker, 3 major = fehlende Nachweise, minors behoben in 195c5c1).

Delegation: Doku-Update an omp-task-Worker (MiniMax) | abgebrochen, weil Kontingent erschöpft (429), selbst erledigt; Review an Reviewer-Agent (Codex) erledigt.
