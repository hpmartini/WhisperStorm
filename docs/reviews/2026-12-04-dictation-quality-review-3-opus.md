# Review PR #13 (1c379bd..124f805): Diktatqualität

## blocker
Keine.

## major
- **`scripts/dictation-bench/main.swift:82-83` und `NACHWEISE.md:10,13`: AC-4 (und das „Baseline“-Rot von AC-1) ist nicht gegen die Baseline belegt.** Der Modus `baseline` läuft durch den *heutigen* `WhisperKitProvider`, also mit dem neuen `cleanedText`, Segment-Join und erweiterter Floskelliste. Er unterscheidet sich von `rules` deshalb nur durch die Vokabelregeln. Das Ergebnis „116/1648 = 116/1648, wortgleich“ ist darum fast tautologisch und sagt nichts über den Endtext von 1442. Den Vertrag erfüllt das nicht: „≤ Baseline-Build“ wird so nicht nachgewiesen.
  **Abhilfe:** Diese Messung braucht kein Gerätefenster. Den Endtext-Schritt von 1442 im Bench originalgetreu nachbilden (alter `isNoiseHallucination`, Join über `result.text`) und auf dem 34er-Korpus neu messen. Das Etikett „baseline (1442)“ in `NACHWEISE.md:10` erst danach verwenden.

## minor
- **`Tests/LegacyDictationModeTests.swift:3-14`: Die Kernanforderung ist nur indirekt getestet.** Geprüft wird nur das Prädikat `isLegacy`. Die eigentliche Migration (`HotkeyManager.swift:16-24`) und das Zurücklesen in `AppSettings.swift:158` hat kein Test abgedeckt. Fällt der Guard in `migrateLegacyDictationMode` wieder weg, bleibt der Test grün.
  **Abhilfe:** Die Defaults-Logik nach `LegacyDictationMode.migrate(defaults:onPushToTalk:)` ziehen und mit `UserDefaults(suiteName:)` testen:
  - `atEnd` und `live` bleiben erhalten,
  - `toggle` wird entfernt,
  - `pushToTalk` ruft den Callback und wird entfernt,
  - danach liefert `AppSettings(defaults:)` den erwarteten Modus.
- **`Sources/App/DictationCoordinator.swift:370-386,424-434`: Neues Fristverhalten ohne Test, Verlust im Modus „No preview“.**
  - Bei Zeitüberschreitung ohne Vorschau, also in Hapes bevorzugtem Modus `atEnd`, ist das Diktat ganz verloren. Auf main wartete der klassische Pfad unbegrenzt.
  - Ein spätes Ergebnis wird verworfen, und `lastTranscript` bleibt auf dem Text des vorherigen Diktats.
  - Esc wirkt während „Loading model…“ (bis 15 min) nicht.
  - **Abhilfe:** Spätes Ergebnis in die Zwischenablage legen und eine Notification zeigen. `reportTimeout` als reine Entscheidungsfunktion herauslösen und testen (kein Cmd+V, Zwischenablage nur bei Vorschau).
- **`DictationCoordinator.swift:392` mit `ControlSocketServer.swift:225,246`: Socket-Text kann in eine fremde App eingefügt werden.** Der Socket gibt nach 110 s auf und setzt `deliveryMode = .hotkey` zurück. Die neue Frist beträgt 60 s plus die halbe Aufnahme, ab etwa 100 s Aufnahme also mehr als 110 s. Ein später Socket-Text geht dann per Cmd+V in die App im Vordergrund. Die Lücke gab es schon vorher; die Fristen schließen sie nicht, und der Vertrag nennt „Tastatur-Eingriffe in fremde Apps“ ausdrücklich.
  **Abhilfe:** `deliveryMode` in `stopDictation` festhalten und an `runTranscription` übergeben.
- **`Packages/.../WhisperKitProvider.swift:147`: Diktierter Klammertext kann verloren gehen.** `isAnnotationOnly` gilt jetzt je Segment statt für das ganze Ergebnis. Ein Segment, das nur aus einer Klammer besteht („(siehe Anhang)“), fällt dadurch weg.
  **Abhilfe:** Nur `[…]` und `*…*` als Annotation werten, runde Klammern nicht.
- **`NACHWEISE.md:12-13`: Messstand weicht vom PR-Head ab.** Gemessen wurde an aaf8063, der PR-Head ist 124f805. Ob dazwischen `WhisperKitProvider` oder `Vocabulary` geändert wurden, ist nicht belegt.
  **Abhilfe:** Vermerken, dass beide unverändert sind, oder auf 124f805 neu messen.
- **`NACHWEISE.md:15,17`: Veraltet und zu positiv.**
  - Dort steht „PR … offen“, obwohl PR #13 existiert.
  - Zitiert wird nur Review 1 mit „minors behoben“. Review 2 mit M1 und M2 sowie den offenen minors (Socket, Esc beim Laden, toter Prompt-Filter, alter Kopf in der `vocabulary.txt`) fehlt.
  - **Abhilfe:** Beide Reviews und die offenen Punkte aufführen.

## nit
- **`WhisperKitProvider.swift:120-146`:** Der Filter für Prompt-Echos ist in der App unerreichbar, weil nirgends ein Prompt gesetzt wird. Der Kommentar sagt, „Glossar: Thank you.“ werde verworfen. Tatsächlich fällt nur das Label weg. Als bench-only kennzeichnen oder entfernen.
- **`WhisperKitProvider.swift:115`:** Die Segmente werden jetzt mit `" "` zusammengefügt. Ein Wort, das an der 30-s-Fenstergrenze geteilt wird, bekommt dadurch ein Leerzeichen. Gemessen hatte das keine Wirkung.
- **Installation:** Der alte Migrationsfehler hat Hapes `atEnd` bereits gelöscht. Nach der Installation startet die App deshalb auf `.live`. Das ist jetzt harmlos (Vorschau nur im Overlay), sollte Hape aber gesagt werden. Das Label „When recording stops“ heißt jetzt „No preview“.

## geprüft ohne Fund
- **dictationMode übersteht einen Neustart:**
  - `AppSettings.swift:100-102` speichert per `didSet`, `:158` liest beim Start.
  - Die Migration (`HotkeyManager.swift:18`) löscht nur `toggle`/`pushToTalk`.
  - Legacy-Werte ergeben über `DictationMode(rawValue:)` nil und damit `.live`. Das passt unabhängig davon, ob `AppSettings.shared` vor oder nach der Migration erzeugt wird.
  - Bei `pushToTalk` wandert der Shortcut wie bisher mit.
  - Kein anderer Code schreibt oder löscht den Key.
- **Insertion:** Es gibt nur noch einen Pfad, einmal `TextInserter.insert` (`DictationCoordinator.swift:393`). `reportTimeout` schreibt nur in die Zwischenablage, ohne Cmd+V, und zeigt einen sichtbaren Fehler. `LiveFieldTyper`, `FieldSync` und `ClipboardMirror` sind entfernt.
- **Overlay:** Das Panel bleibt nicht aktivierend; `liveLine` erscheint nur dort. `AudioLevelStore` ist unberührt.
- **prepare():** Teure Arbeit bleibt in `prepare()` (eigene Frist, `:370`); `transcribe()` ist unverändert.
- **Start:** Die Aufnahme startet vor Tap und Vorschau, ohne `await` dazwischen (`:254-258`). `stopAfterStart` funktioniert weiter.
- **Ausstiege:** Zu kurz, still, Esc und beide Gerätefehler rufen alle `disarm()` und `stopPreview()` auf.
- **Nebenläufigkeit:**
  - `LivePreview`: Ein Recognizer, der erst nach `stop()` fertig startet, wird abgebrochen, und späte Ergebnisse prüfen `stopped`.
  - `LiveFeeder` arbeitet seriell; der Slot wird geleert, bevor er stoppt.
  - `transcribe`/`prepare` laufen `nonisolated` außerhalb des Main-Actors.
- **EscapeKeyTap:** Die Filterlogik ist identisch mit #6. Die Maske umfasst nur noch Tasten, keine Mausklicks, und es wird nur Esc geschluckt.
- **Socket-Aufnahmen** bekommen keine Vorschau.
- **Vokabular:** Der Prompt fällt weg; das ist gemessen und in SPEC, README und TASK dokumentiert. Die Vokabelregeln bleiben als Funktion.
- **Doku:** SPEC, README und PROMPT passen zum Code.

Gelesen habe ich nur Diff und Baum; ausgeführt habe ich nichts, also weder Tests noch Bench. Die Zahlen 45/45 und 19/19 stammen aus NACHWEISE und Review 2.

Urteil: mergebar ja. Im Code gibt es keinen Blocker. Bevor der Vertrag als erfüllt gilt, sollten der major zu AC-4 und die Korrekturen an NACHWEISE erledigt sein, zusätzlich zum bekannt offenen AC-5.
