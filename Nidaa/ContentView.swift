import AVFoundation
import SwiftUI

struct ContentView: View {
    var body: some View {
        NidaaWebView(url: NidaaConfig.appURL)
            .ignoresSafeArea()
            .task {
                // Micro natif sans bloquer l'UI (pas de proxy localhost — causait page noire)
                await Self.requestMic()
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
                AVAudioSession.sharedInstance().requestRecordPermission { _ in once() }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { once() }
        }
        await MainActor.run { SipEngine.shared.bootstrapAudio() }
    }
}

#Preview {
    ContentView()
}
