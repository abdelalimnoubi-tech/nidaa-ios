import Foundation
import AVFoundation

/// P1 stub + hook for Linphone SDK (P2). Same surface as Android SipBridge.
/// Does not touch the remote API — only local SIP peer registration later.
final class SipEngine {
    static let shared = SipEngine()

    private(set) var ready = false
    private(set) var muted = false
    private var inCall = false

    /// Injected by WebView coordinator to push status → JS (AndroidSip.onStatus).
    var onStatus: ((String) -> Void)?

    private init() {}

    func bootstrapAudio() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth, .defaultToSpeaker])
            try session.setActive(true)
            ready = true
            emit("sip_audio_ready")
        } catch {
            ready = false
            emit("sip_audio_error:\(error.localizedDescription)")
        }
    }

    /// P1: signals UI; P2: replace with Linphone Core dial.
    func dial(_ target: String) {
        let dest = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dest.isEmpty else {
            emit("dial_empty")
            return
        }
        if !ready { bootstrapAudio() }
        inCall = true
        muted = false
        // P2: linphoneCore.invite("sip:\(dest)@\(NidaaConfig.sipHost)")
        emit("dial_stub:\(dest)")
        emit("call_outgoing:\(dest)")
    }

    func hangup() {
        inCall = false
        muted = false
        // P2: linphoneCore.terminateCall(...)
        emit("hangup_ok")
    }

    func toggleMute() {
        muted.toggle()
        // P2: linphoneCore.microphoneEnabled = !muted
        emit(muted ? "mute_on" : "mute_off")
    }

    func isReady() -> Bool { ready }

    private func emit(_ msg: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onStatus?(msg)
        }
    }
}
