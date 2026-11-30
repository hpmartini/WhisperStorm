import AVFoundation
import CoreAudio

// play <device name> <wav> [--ptt <expected front app>]: plays the file on that output device and returns when it
// has finished. Used with a loopback device (e.g. "Hue Sync Audio") selected as WhisperStorm's microphone. With
// --ptt it holds WhisperStorm's push-to-talk shortcut (⌥Space) from right before the first sample until right after
// the last, like a user who starts speaking at key-down and releases at the last word. If another app came to the
// front meanwhile, it presses Esc first (WhisperStorm cancels, nothing is pasted). Keys are always released, also on
// SIGINT/SIGTERM and when playback stalls (timeout: file length + 10 s).
import AppKit
let args = CommandLine.arguments
func deviceID(named name: String) -> AudioDeviceID? {
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids)
    for id in ids {
        var nameAddress = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var cfName: Unmanaged<CFString>?
        var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &nameAddress, 0, nil, &nameSize, &cfName) == noErr, let cfName else { continue }
        var outAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var streamSize: UInt32 = 0
        AudioObjectGetPropertyDataSize(id, &outAddress, 0, nil, &streamSize)
        if cfName.takeRetainedValue() as String == name, streamSize > 0 { return id }
    }
    return nil
}
guard let device = deviceID(named: args[1]) else { print("no output device \(args[1])"); exit(2) }
let file = try AVAudioFile(forReading: URL(fileURLWithPath: args[2]))
let engine = AVAudioEngine()
var id = device
AudioUnitSetProperty(engine.outputNode.audioUnit!, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
let player = AVAudioPlayerNode()
engine.attach(player)
engine.connect(player, to: engine.mainMixerNode, format: file.processingFormat)
try engine.start()
let pttIndex = args.firstIndex(of: "--ptt")
let expectedFront = pttIndex.flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
let keys = CGEventSource(stateID: .hidSystemState)
func key(_ code: CGKeyCode, _ down: Bool, _ flags: CGEventFlags) {
    let event = CGEvent(keyboardEventSource: keys, virtualKey: code, keyDown: down)!
    event.flags = flags
    event.post(tap: .cghidEventTap)
}
func releasePTT() {
    guard expectedFront != nil else { return }
    key(49, false, .maskAlternate); usleep(30_000); key(58, false, [])
}
for sig in [SIGINT, SIGTERM] {
    signal(sig) { _ in releasePTT(); exit(1) }
}
if expectedFront != nil { key(58, true, .maskAlternate); usleep(30_000); key(49, true, .maskAlternate) }
let done = DispatchSemaphore(value: 0)
player.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { _ in done.signal() }
player.play()
let seconds = Double(file.length) / file.processingFormat.sampleRate
let finished = done.wait(timeout: .now() + seconds + 10) == .success
if let expectedFront, NSWorkspace.shared.frontmostApplication?.localizedName != expectedFront || !finished {
    key(53, true, []); usleep(30_000); key(53, false, [])
    print("aborted: front app changed or playback stalled")
}
releasePTT()
engine.stop()
