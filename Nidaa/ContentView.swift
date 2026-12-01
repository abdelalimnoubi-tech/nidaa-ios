import SwiftUI

struct ContentView: View {
    @State private var url: URL?
    @State private var phase = "نداء…"

    var body: some View {
        Group {
            if let url {
                NidaaWebView(url: url)
            } else {
                ZStack {
                    Color(red: 0.86, green: 0.18, blue: 0.22)
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(.white)
                        Text(phase)
                            .foregroundStyle(.white)
                            .font(.headline)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .task { await boot() }
    }

    @MainActor
    private func boot() async {
        phase = "الميكروفون…"
        await AppPermissions.requestAll()

        phase = "SIP…"
        let proxyOk = await LocalApiProxy.shared.startReady(timeoutSeconds: 5)

        // 127.0.0.1 = secure context (micro + JsSIP INVITE). Sinon API directe (UI ok, micro WebRTC fragile).
        if proxyOk {
            phase = "تحميل…"
            url = NidaaConfig.appURL(viaLocalProxy: true)
        } else {
            phase = "تحميل (مباشر)…"
            url = NidaaConfig.appURL(viaLocalProxy: false)
        }
    }
}

#Preview {
    ContentView()
}
