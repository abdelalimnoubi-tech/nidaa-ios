import AVFoundation
import Foundation
import UserNotifications

/// Demandes système micro + notifications (dialogues iOS). Client-only.
enum AppPermissions {
    static func requestAll() async {
        await requestMic()
        await requestNotifications()
        await MainActor.run {
            SipEngine.shared.bootstrapAudio()
        }
    }

    private static func requestMic() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var done = false
            let once = {
                guard !done else { return }
                done = true
                cont.resume()
            }
            DispatchQueue.main.async {
                let session = AVAudioSession.sharedInstance()
                // Active la session avant la demande → dialogue plus fiable
                try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .defaultToSpeaker])
                try? session.setActive(true)
                session.requestRecordPermission { _ in once() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { once() }
        }
    }

    private static func requestNotifications() async {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }
}
