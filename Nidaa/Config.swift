import Foundation

/// Client-only config. Same endpoints as Android BuildConfig — does not modify the server.
enum NidaaConfig {
    static let apiBase = "http://5.129.232.224:8787"
    static let sipHost = "5.129.232.224"
    static let sipUser = "nidaaapp"
    static let sipPass = "Nawal@2026"

    static let versionName = "1.1.14-ios"
    static let versionCode = 26

    static func appURL(viaLocalProxy: Bool) -> URL {
        let base = viaLocalProxy
            ? "http://localhost:\(LocalApiProxy.shared.localURL.port ?? 18787)"
            : apiBase
        var c = URLComponents(string: base)!
        c.queryItems = [
            URLQueryItem(name: "native_sip", value: "1"),
            URLQueryItem(name: "platform", value: "ios"),
            URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970 * 1000)))
        ]
        return c.url!
    }
}
