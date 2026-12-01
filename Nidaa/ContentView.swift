import AVFoundation
import SwiftUI

struct ContentView: View {
    @State private var url: URL?
    @State private var errorText: String?

    var body: some View {
        Group {
            if let url {
                NidaaWebView(url: url)
            } else if let errorText {
                Text(errorText)
                    .foregroundStyle(.white)
                    .padding()
            } else {
                ProgressView("نداء…")
                    .tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .ignoresSafeArea()
        .task {
            await bootstrap()
        }
    }

    @MainActor
    private func bootstrap() async {
        // Permission micro NATIVE (dialogue système) — indépendant du WebView HTTP.
        await requestMic()

        let port: UInt16 = await withCheckedContinuation { cont in
            var done = false
            LocalApiProxy.shared.start { result in
                guard !done else { return }
                done = true
                switch result {
                case .success(let p): cont.resume(returning: p)
                case .failure:
                    cont.resume(returning: 0)
                }
            }
        }

        if port == 0 {
            // Fallback: URL directe (mic WebRTC peut échouer hors secure context)
            errorText = nil
            url = NidaaConfig.appURL(viaLocalProxyPort: nil)
            return
        }
        url = NidaaConfig.appURL(viaLocalProxyPort: port)
    }

    private func requestMic() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            AVAudioSession.sharedInstance().requestRecordPermission { _ in
                cont.resume()
            }
        }
        SipEngine.shared.bootstrapAudio()
    }
}

#Preview {
    ContentView()
}
