/// Values of the pre-2026 hotkey-mode setting ("toggle" / "pushToTalk"), stored under the key "dictationMode",
/// which `AppSettings.dictationMode` (live / atEnd) reuses. Only these may be migrated and removed; removing the
/// key regardless reset "When recording stops" to live on every launch (2026-11-30).
enum LegacyDictationMode {
    static func isLegacy(_ value: String) -> Bool {
        value == "toggle" || value == "pushToTalk"
    }
}
