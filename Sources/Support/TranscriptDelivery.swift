import Foundation

/// Who receives a dictation's text: the frontmost app (hotkey) or the socket client that asked for it.
enum DeliveryMode { case hotkey, socket }

/// Only a hotkey dictation is pasted. A socket client reads the text over the wire; pasting it as well would
/// type it into whatever app is in front.
func pastesFinalText(delivery: DeliveryMode) -> Bool {
    delivery == .hotkey
}

enum LateTranscriptAction: Equatable {
    /// Clipboard only, no Cmd+V: the user has moved on and the focused app is not the one they dictated into.
    case copyToClipboard(String)
    /// The socket client has given up; nothing may be pasted or written to the clipboard.
    case rememberOnly(String)
    /// A newer dictation has started: its clipboard and last transcript stay; the user is only told.
    case notifyOnly(String)
    case discard
}

/// What to do with a transcript that arrives after its deadline has already been reported as a timeout.
func lateTranscriptAction(text: String?, delivery: DeliveryMode, newerDictationStarted: Bool) -> LateTranscriptAction {
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .discard }
    if newerDictationStarted { return pastesFinalText(delivery: delivery) ? .notifyOnly(text) : .discard }
    return pastesFinalText(delivery: delivery) ? .copyToClipboard(text) : .rememberOnly(text)
}
