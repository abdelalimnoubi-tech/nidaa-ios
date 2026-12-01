import SwiftUI

struct ContentView: View {
    var body: some View {
        NidaaWebView(url: NidaaConfig.appURL)
            .ignoresSafeArea()
    }
}

#Preview {
    ContentView()
}
