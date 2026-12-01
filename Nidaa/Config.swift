import Foundation

/// Client-only config. Same endpoints as Android BuildConfig — does not modify the server.
enum NidaaConfig {
    static let apiBase = "http://5.129.232.224:8787"
    static let sipHost = "5.129.232.224"
    static let sipUser = "nidaaapp"
    static let sipPass = "Nawal@2026"

    static let versionName = "1.1.10-ios"
    static let versionCode = 22

    /// Prefer localhost proxy (secure context for mic). Fallback = remote IP.
    static func appURL(viaLocalProxyPort port: UInt16?) -> URL {
        let base: String
        if let port, port > 0 {
            base = "http://localhost:\(port)"
        } else {
            base = apiBase
        }
        var c = URLComponents(string: base)!
        c.queryItems = [
            URLQueryItem(name: "native_sip", value: "1"),
            URLQueryItem(name: "platform", value: "ios"),
            URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970 * 1000)))
        ]
        return c.url!
    }
}
