import SwiftUI

struct ContentView: View {
    var body: some View {
        NidaaWebView(url: NidaaConfig.appURL)
            .ignoresSafeArea()
            // Ne PAS demander micro/notif au boot — ça vole le focus et bloque le clic Google.
            // Les permissions seront demandées au 1er appel (bridge).
    }
}

#Preview {
    ContentView()
}
