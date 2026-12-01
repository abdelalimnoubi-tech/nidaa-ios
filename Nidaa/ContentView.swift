import AVFoundation
import SwiftUI

struct ContentView: View {
    @State private var url: URL?

    var body: some View {
        Group {
            if let url {
                NidaaWebView(url: url)
            } else {
                ZStack {
                    Color(red: 0.86, green: 0.18, blue: 0.22) // rouge Nidaa — pas noir mort
                    ProgressView("نداء…")
                        .tint(.white)
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .task {
            await bootstrap()
        }
    }

    @MainActor
    private func bootstrap() async {
        // 1) Micro en parallèle (ne bloque JAMAIS l'UI)
        Task.detached { await Self.requestMic() }

        // 2) Proxy localhost avec timeout court — sinon URL API directe (évite page noire)
        let port = await Self.startProxyWithTimeout(seconds: 2.0)
        url = NidaaConfig.appURL(viaLocalProxyPort: port > 0 ? port : nil)
    }

    private static func startProxyWithTimeout(seconds: Double) async -> UInt16 {
        await withCheckedContinuation { cont in
            var done = false
            let finish: (UInt16) -> Void = { p in
                guard !done else { return }
                done = true
                cont.resume(returning: p)
            }
            LocalApiProxy.shared.start { result in
                switch result {
                case .success(let p): finish(p)
                case .failure: finish(0)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                finish(0)
            }
        }
    }

    private static func requestMic() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var resumed = false
            let once = {
                guard !resumed else { return }
                resumed = true
                cont.resume()
            }
            DispatchQueue.main.async {
                AVAudioSession.sharedInstance().requestRecordPermission { _ in
                    once()
                }
            }
            // Si le dialogue ne revient jamais
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { once() }
        }
        await MainActor.run { SipEngine.shared.bootstrapAudio() }
    }
}

#Preview {
    ContentView()
}
