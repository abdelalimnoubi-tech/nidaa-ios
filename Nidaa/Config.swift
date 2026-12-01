import Foundation

/// Client-only config. Same endpoints as Android BuildConfig — does not modify the server.
enum NidaaConfig {
    /// HTTPS reverse-proxy (Apache) → :8787. Android garde l’IP HTTP.
    static let apiBase = "https://nidaa.5.129.232.224.sslip.io"
    /// Cible finale dès DNSSEC noota.it OK : https://nidaa.noota.it
    static let sipHost = "5.129.232.224"
    static let sipUser = "nidaaapp"
    static let sipPass = "Nawal@2026"

    static let versionName = "1.1.17-ios"
    static let versionCode = 29

    /// URL API directe (Firebase Google marche). Pas de proxy localhost au boot.
    static var appURL: URL {
        var c = URLComponents(string: apiBase)!
        c.queryItems = [
            URLQueryItem(name: "native_sip", value: "1"),
            URLQueryItem(name: "platform", value: "ios"),
            URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970 * 1000)))
        ]
        return c.url!
    }
}
