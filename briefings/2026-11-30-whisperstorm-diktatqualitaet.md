# Ziel-Vertrag: WhisperStorm – Diktatqualität wiederherstellen, Live-Konzept neu denken

## The Job
Hapes Diktate wieder vollständig und korrekt ins Feld bringen: kein abgeschnittener Anfang oder Schluss, Endtext mindestens so gut wie vor dem Live-Diktat. Ursache in der Live-Strecke belegen, Konzept neu entscheiden (Live-Anzeige und endgültiger Text getrennt denken), umsetzen, messen, installieren.

## Why
Hape diktiert den ganzen Tag in Agent-Chats, Terminals und Mails. Seit dem Live-Diktat (PR #7, 24.11.; Folge-PRs #8–#12) muss er jedes Transkript korrigieren, oft fehlt die Hälfte am Anfang oder Ende; während des Sprechens werden Teile eingefügt und ersetzt, das Endergebnis ist „fast nur Müll“. Die App ist kaum benutzbar.

## Guardrails
- Repo `~/REPOS/apps/WhisperStorm`, eigener Worktree; lokaler `main` steht auf `290be4d`, GitHub-`main` auf `1c379bd0` – vor Arbeit abgleichen, nichts verwerfen.
- Bleibt: Esc-Fix (#6), Push-to-Talk, Mikrofon-Vorrang und Ducking-Ausnahme für TapeStorm, Vokabelliste (#11) als Funktion – ihr Einfluss auf Whisper wird aber gemessen, nicht vorausgesetzt.
- Nur kostenlose Bausteine auf dem Gerät. TapeStorm-Repo nicht anfassen.
- Installation nur, wenn die App idle ist und keine Aufnahme läuft; vorher Rollback-Kopie unter `~/Library/Application Support/WhisperStorm/rollback/`. Installationen kündigst du dem App-Orchestrator an.
- Umsetzung über omp-`task`-Worker, keine Claude-Worker (Kontingent); Review durch Codex.

## Done means
| ID | Bedingung | Nachweis |
| --- | --- | --- |
| AC-1 | Fehler reproduziert, bevor etwas geändert wird: Korpus aus ≥ 20 deutschen Diktaten (5–90 s, Sprechbeginn direkt nach Tastendruck, Ende direkt vor Loslassen, Fachbegriffe) mit Referenztext; Messskript liefert je Build Wortfehlerrate und Wortverlust an Anfang/Ende | Skript im Repo, Ausgabe für aktuellen Build (rot) und Baseline `WhisperStorm-2026-11-24-1442.app` |
| AC-2 | Ursache belegt (z. B. Abschnittsgrenzen, Timeout-Rückfall auf Apple-Livetext seit #12, Vokabel-Prompt, Audio-Puffer am Start/Ende) | Log-/Messbefund je Hypothese im Handoff |
| AC-3 | 0 Diktate im Korpus mit fehlenden Wörtern am Anfang oder Ende | Messskript, neuer Build |
| AC-4 | Wortfehlerrate des Endtexts ≤ Baseline-Build auf demselben Korpus | Messskript, Tabelle vorher/nachher |
| AC-5 | Endtext im Feld und in der Zwischenablage identisch und vollständig; kein stiller Rückfall auf Livetext | echter Lauf in TextEdit und Terminal, Log-Auszug |
| AC-6 | PR mit Tests grün, Codex-Review ohne Blocker, gemergt und installiert | PR-Link, Testausgabe, Installationsprotokoll |

## Ambition
- Altitude: Diktieren ist wieder verlässlicher als Tippen.
- Depth: echte Audioaufnahmen statt Annahmen; Differenzmessung Baseline gegen jeden PR #7–#12 (Bisect über die Rollback-Builds), WER je Build; Annahme „Live-Korrektur ist das Problem“ gegen „Endpass/Timeout ist das Problem“ prüfen. Zielstufen: Minimum = Baseline-Qualität, Ziel = Baseline plus Livetext ohne Störung, Stretch = WER unter Baseline.
- Crew: Sprachtechnik (Segmentierung, VAD), UX (was live erscheint, darf nichts kaputt machen).

## Prüfung
langlebig · unabhängig · tägliches Arbeitswerkzeug, Tastatur-Eingriffe in fremde Apps.

## First on approval
Korpus und Messskript bauen, Baseline gegen aktuellen Build messen. Ist die Baseline messbar besser: sofort dem App-Orchestrator melden, damit Hape als Zwischenlösung den Rollback-Build bekommt, während der Fix läuft.

## Annahmen
- Hapes echte Stimme fehlt im Korpus; falls lokale Sprachsynthese (polyvoice) die Fehler nicht zeigt, bittet der Agent Hape über den App-Orchestrator um 10 Testsätze. (vorgeschlagen)
- Live-Anzeige darf entfallen oder nur im Overlay laufen, wenn das Qualität sichert. (vorgeschlagen)
- Zielinstallation ohne weitere Freigabe, nach Ankündigung. (vorgeschlagen)
