import AVFoundation

/// Shared audio session. `playAndRecord` lets alert tones and wake-word recognition run at the
/// same time; an active session + the `audio` background mode keeps the app alive in the background.
enum AudioSessionManager {
    static func activate() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.mixWithOthers, .defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP]
            )
            try session.setActive(true)
        } catch {
            print("IzzyDrive: audio session activation failed: \(error)")
        }
    }

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
