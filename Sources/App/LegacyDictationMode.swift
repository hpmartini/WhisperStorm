import Foundation

/// Values of the pre-2026 hotkey-mode setting ("toggle" / "pushToTalk"), stored under the key "dictationMode",
/// which `AppSettings.dictationMode` (live / atEnd) reuses. Only these may be migrated and removed; removing the
/// key regardless reset "When recording stops" to live on every launch (2026-11-30).
enum LegacyDictationMode {
    static func isLegacy(_ value: String) -> Bool {
        value == "toggle" || value == "pushToTalk"
    }

    static let key = "dictationMode"

    /// Removes a legacy value from `defaults`; a push-to-talk user first gets `onPushToTalk` to carry the key over.
    /// Current values (atEnd / live) and an absent key are left alone.
    static func migrate(defaults: UserDefaults, onPushToTalk: () -> Void) {
        guard let mode = defaults.string(forKey: key), isLegacy(mode) else { return }
        if mode == "pushToTalk" { onPushToTalk() }
        defaults.removeObject(forKey: key)
    }
}
