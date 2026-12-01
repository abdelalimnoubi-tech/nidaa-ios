import Foundation
import AVFoundation

/// Audio session + bridge status for iOS.
/// Real SIP INVITE/voice = JsSIP/WebRTC in WKWebView (same Asterisk as Android Linphone).
/// Native Linphone SDK = P2 later — not required for INVITE if secure context + mic OK.
final class SipEngine {
    static let shared = SipEngine()

    private(set) var ready = false
    private(set) var muted = false
    private var inCall = false

    var onStatus: ((String) -> Void)?

    private init() {}

    func bootstrapAudio() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .defaultToSpeaker])
            try session.setActive(true, options: [])
            ready = true
            emit("sip_audio_ready")
        } catch {
            ready = false
            emit("sip_audio_error:\(error.localizedDescription)")
        }
    }

    /// Fallback only — primary path is JsSIP startSip (INVITE). Avoids eternal Calling.
    func dial(_ target: String) {
        let dest = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dest.isEmpty else {
            emit("dial_empty")
            return
        }
        if !ready { bootstrapAudio() }
        inCall = true
        muted = false
        emit("dial_stub:\(dest)")
        emit("call_outgoing:\(dest)")
    }

    func hangup() {
        inCall = false
        muted = false
        emit("hangup_ok")
    }

    func toggleMute() -> Bool {
        muted.toggle()
        emit(muted ? "mute_on" : "mute_off")
        return muted
    }

    func isReady() -> Bool { ready }

    private func emit(_ msg: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onStatus?(msg)
        }
    }
}
