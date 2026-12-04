# Review PR #13 (1c379bd..38dfba4) gegen den Vertrag „Diktatqualität“

## blocker
Keine.

## major
Keine.

## minor

1. **Eine späte Whisper-Antwort kann die Zwischenablage einer neueren Diktat-Aufnahme überschreiben.** Betroffen ist `Sources/App/DictationCoordinator.swift:386-391` zusammen mit `:446-464`.
   - Ablauf: Nach einer Zeitüberschreitung steht die App auf `.error`, und der Nutzer kann sofort neu diktieren.
   - `WhisperKitProvider` ist ein Actor und kann bei `await pipe.transcribe` erneut betreten werden. Ein zweiter Lauf kann also fertig werden und Text X einfügen, solange der hängende Lauf noch weiterläuft.
   - Kommt danach das späte Ergebnis Y, schreibt `handleLateTranscript` Y in die Zwischenablage und in `lastTranscript`. Im Feld steht X, in der Zwischenablage Y.
   - Das verletzt die AC-5-Zusage „Feld und Zwischenablage identisch“ für das neuere Diktat. Der Fall ist selten, aber genau dafür gibt es diesen Pfad.
   - Abhilfe: eine Diktat-Generation zählen (beim Start hochzählen und in `lateResult` mitnehmen). Ein spätes Ergebnis kommt nur dann in die Zwischenablage, wenn seitdem kein neues Diktat begonnen hat. Sonst bleibt es bei Log und Hinweis, eventuell nur `lastTranscript`. Die Entscheidung gehört als reine Funktion in `lateTranscriptAction` und braucht einen eigenen Test.

2. **Läuft das Laden des Modells in die Frist, geht das Diktat verloren.** Betroffen ist `DictationCoordinator.swift:374-379`.
   - `withDeadline` hat für `prepare` kein `onLate`. Nach 15 Minuten gibt es nur eine Fehlermeldung, und die Samples werden verworfen.
   - Bei einer Zeitüberschreitung der Transkription dagegen wird das Ergebnis nachgeliefert. Das Verhalten ist also uneinheitlich.
   - Abhilfe: Nach einem späten `prepare` die Transkription nachholen und über denselben Weg ausliefern, mit der Absicherung aus Punkt 1. Oder die Lücke wenigstens in NACHWEISE.md unter „Offen“ nennen.

3. **Das Zeitüberschreitungs- und Spätergebnis-Verhalten ist nicht dokumentiert.** Betroffen ist `SPEC.md:300` (2. Result insertion).
   - Laut SPEC wird bei Zeitüberschreitung nichts eingefügt, und die Vorschau kommt in die Zwischenablage.
   - Dass ein spätes Whisper-Ergebnis danach die Zwischenablage ersetzt und eine Notification auslöst (`handleLateTranscript`), steht weder in SPEC noch in README.
   - Für ein Werkzeug, das in fremde Apps schreibt, ist ein Wechsel der Zwischenablage ohne Ankündigung überraschend.
   - Abhilfe: einen Satz in SPEC §2 ergänzen, ebenso die Log-Zeile `LATE …`.

4. **Die Abläufe im Coordinator sind nur über reine Hilfsfunktionen getestet.** Betroffen sind `DictationCoordinator.swift:323-344` und `:432-442`.
   - Diese Verhaltensänderungen haben keinen Test:
     - Aufnahme startet vor der Vorschau (`startDictation`, Zeile 253 vor 257).
     - Esc lässt die Zwischenablage unberührt.
     - `reportTimeout` kopiert nur bei `.hotkey` und nicht leerer Vorschau.
   - `DictationCoordinator` gehört nicht zum Test-Target. Geprüft werden nur `pastesFinalText`, `lateTranscriptAction` und `withDeadline`.
   - Abhilfe: Die Entscheidung in `reportTimeout` als reine Funktion herauslösen, analog zu `lateTranscriptAction`, und testen. Die Reihenfolge Aufnahme vor Vorschau mindestens im Log belegen. AC-5 deckt das später zusätzlich ab.

## nit

- `Sources/App/AppSettings.swift:53-54`: Hape kennt den Eintrag als „When recording stops“, jetzt heißt er „No preview“. Die Bedeutung hat sich geändert, die Umbenennung ist also sachlich richtig. Beim Hinweis zur Installation sollte aber der neue Name genannt werden. In NACHWEISE.md:34 steht er bereits, im Text an den Orchestrator sollte er auch stehen.
- `WhisperKitProvider.swift:137` (Diff-Zeile): `kept.joined(separator: " ")` kann ein Wort trennen, das an der 30-s-Fenstergrenze geteilt wurde. Das ist als offen bekannt und gemessen ohne Wirkung. Ein Test, der die Annahme festhält, wäre billig.
- `WhisperKitProvider.isNoisePhrase`: Das neue `"thank"` verwirft auch ein diktiertes einzelnes „Thank.“. Es liegt in derselben dokumentierten Lücke wie „Thank you.“, sollte aber in NACHWEISE.md:33 mitgenannt werden.
- `Sources/App/LivePreview.swift`, `stop()`: Das lokal gelesene `recognizer` ist `nil`, wenn der Start noch läuft. Das Aufräumen übernimmt dann `guard !stopped` im Start-Task. Das ist korrekt, aber nicht offensichtlich; ein Kommentar würde helfen.

## geprüft ohne Fund

- **`dictationMode` übersteht Neustarts.**
  - `LegacyDictationMode.migrate` (`Sources/App/LegacyDictationMode.swift:12-16`) entfernt nur noch `toggle` und `pushToTalk`. `atEnd`, `live` und ein fehlender Schlüssel bleiben stehen.
  - `AppSettings.shared` liest den Wert vor der Migration (`DictationCoordinator.swift:21` vor `:84`). Ein Altwert ergibt im Speicher und nach dem Löschen auf der Platte beide `.live`, ist also konsistent.
  - `didSet` schreibt nie einen Altwert zurück.
  - Die Tests `Tests/LegacyDictationModeTests.swift` laufen über eine echte `UserDefaults(suiteName:)` plus `AppSettings(defaults:)` und würden rot, wenn die Absicherung fehlt.
  - `pushToTalk`: Der Rückruf läuft genau einmal und übernimmt die Taste (`HotkeyManager.swift:16-21`).
  - NACHWEISE.md:34 sagt offen, dass Hapes `atEnd` durch den alten Fehler bereits verloren ist.
- **Einfügen:** Es gibt nur noch einen Weg, `TextInserter.insert` (Zwischenablage, dann einmal Cmd+V, ohne Wiederherstellen). Kein Tippen während der Aufnahme, keine zwischenzeitlichen Schreibvorgänge in die Zwischenablage, Esc ändert nichts. `LiveFieldTyper`, `FieldSync` und `ClipboardMirror` sind vollständig entfernt, es bleiben keine Reste im Code.
- **Kein stiller Rückfall auf den Livetext:** Bei Zeitüberschreitung kommt ein sichtbarer Fehler, und nichts wird eingefügt (`reportTimeout`). Der Socket-Weg legt bei Zeitüberschreitung nichts in die Zwischenablage. `deliveryMode` wird beim Stopp festgehalten (`:519`), ein später Socket-Text wird also nie eingefügt.
- **`withDeadline`/`ResumeOnce`:** `onLate` wird genau einmal und nur nach Ablauf der Frist aufgerufen. Kommt das Ergebnis vor `set`, ist das abgedeckt. Getestet in `Tests/DeadlineTests.swift`.
- **Nebenläufigkeit der Vorschau:** `LivePreviewSlot` ist durch ein Lock geschützt. Der Slot wird vor `preview.stop()` geleert, der Feeder hat eine eigene serielle Queue. `LivePreview` liegt auf dem MainActor, und der Start-Task prüft `stopped`. Die Wege für Abbruch, Gerätefehler, kurze Aufnahmen und Stille rufen alle `stopPreview()` auf.
- **Esc-Fix (#6):** `EscapeKeyFilter` ist unverändert (nur umgezogen), die Tests laufen weiter. Der Tap reagiert jetzt nur noch auf Tastatur-Events, keine Mausereignisse mehr.
- **Invarianten aus CLAUDE.md:**
  - Das Overlay bleibt ein nicht-aktivierendes `NSPanel`, nur der `finishNotice`-Zweig ist entfernt.
  - `AudioLevelStore` ist nicht angefasst. `liveLine` ändert sich im Takt der Erkennung, nicht im Takt der Audio-Puffer.
  - Das teure Laden steckt weiter in `prepare()`, das jetzt eine Frist hat. `rawResults` ist nur für den Bench.
  - Neue Auslöser hängen am Coordinator. Code und UI-Texte sind auf Englisch.
- **Leitplanken:** Push-to-Talk, Mikrofon-Vorrang und Ducking sind unverändert. Die Vokabelliste bleibt als Nachbearbeitung erhalten. Dass der Prompt wegfällt, ist gemessen und begründet (p04 verliert das Anfangswort, der Prompt sickert in den Text). „Messen statt voraussetzen“ ist damit erfüllt.
- **NACHWEISE.md ist ehrlich:**
  - Die Testzahlen passen zum Baum: 57 `func test` in `Tests/`, 21 im Paket.
  - AC-4 vergleicht gegen eine getreue Nachbildung von 1442 (`finalText1442`: VAD, Retry ohne VAD, alter Filter, Zusammenfügen über `result.text`), Ergebnis 7,0 % gegenüber 7,0 %. Es ist offen gesagt, dass das ein synthetischer Korpus ist und das echte 1442-Bundle noch fehlt.
  - AC-3, AC-5 und AC-6 sind korrekt als offen bzw. teilweise offen gekennzeichnet.
  - `project.yml` nimmt die neuen Dateien ins Test-Target auf.

Urteil: mergebar ja (nach AC-5-Echtlauf laut Vertrag; Punkt 1 der minors vor Installation empfohlen)
