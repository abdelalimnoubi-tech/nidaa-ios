import Foundation
import Network

final class LocalApiProxy {
    static let shared = LocalApiProxy()
    private let remoteHost = "5.129.232.224"
    private let remotePort: UInt16 = 8787
    private let listenPort: NWEndpoint.Port = 18787
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "nidaa.proxy", qos: .userInitiated)
    private(set) var isRunning = false
    /// hostname localhost (secure + souvent déjà autorisé Firebase), bind IP 127.0.0.1
    var localURL: URL { URL(string: "http://localhost:\(listenPort.rawValue)")! }
    private init() {}

    func startReady(timeoutSeconds: TimeInterval = 4) async -> Bool {
        let started = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            queue.async {
                if self.isRunning { cont.resume(returning: true); return }
                do {
                    let params = NWParameters.tcp
                    params.allowLocalEndpointReuse = true
                    params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: self.listenPort)
                    let listener = try NWListener(using: params, on: self.listenPort)
                    self.listener = listener
                    var resumed = false
                    listener.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            self.isRunning = true
                            if !resumed { resumed = true; cont.resume(returning: true) }
                        case .failed:
                            self.isRunning = false
                            if !resumed { resumed = true; cont.resume(returning: false) }
                        default: break
                        }
                    }
                    listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
                    listener.start(queue: self.queue)
                    self.queue.asyncAfter(deadline: .now() + timeoutSeconds) {
                        if !resumed { resumed = true; cont.resume(returning: self.isRunning) }
                    }
                } catch { cont.resume(returning: false) }
            }
        }
        guard started else { return false }
        return await healthCheck()
    }

    private func healthCheck() async -> Bool {
        var req = URLRequest(url: localURL.appendingPathComponent("api/app/version"))
        req.timeoutInterval = 3
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            return (resp as? HTTPURLResponse)?.statusCode == 200
        } catch {
            do {
                var r = URLRequest(url: localURL); r.timeoutInterval = 3
                let (_, resp) = try await URLSession.shared.data(for: r)
                return (resp as? HTTPURLResponse) != nil
            } catch { return false }
        }
    }

    private func handle(_ client: NWConnection) {
        let remote = NWConnection(host: NWEndpoint.Host(remoteHost), port: NWEndpoint.Port(rawValue: remotePort)!, using: .tcp)
        var pending = Data(); var remoteReady = false; var headerRewritten = false
        func sendToRemote(_ data: Data) {
            guard !data.isEmpty else { return }
            var out = data
            if !headerRewritten, let s = String(data: data, encoding: .utf8), s.contains("\r\n\r\n") {
                var h = s
                h = h.replacingOccurrences(of: "Host: 127.0.0.1:\(listenPort.rawValue)", with: "Host: \(remoteHost):\(remotePort)")
                h = h.replacingOccurrences(of: "Host: localhost:\(listenPort.rawValue)", with: "Host: \(remoteHost):\(remotePort)")
                h = h.replacingOccurrences(of: "Host: 127.0.0.1\r\n", with: "Host: \(remoteHost):\(remotePort)\r\n")
                if let d = h.data(using: .utf8) { out = d }
                headerRewritten = true
            }
            remote.send(content: out, completion: .contentProcessed { _ in })
        }
        client.stateUpdateHandler = { st in
            if case .failed = st { client.cancel(); remote.cancel() }
            if case .cancelled = st { remote.cancel() }
        }
        remote.stateUpdateHandler = { st in
            if case .failed = st { remote.cancel(); client.cancel() }
            if case .cancelled = st { client.cancel() }
            if case .ready = st {
                remoteReady = true
                if !pending.isEmpty { sendToRemote(pending); pending = Data() }
                self.pump(from: remote, to: client)
            }
        }
        client.start(queue: queue); remote.start(queue: queue)
        func readClient() {
            client.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, done, err in
                if let data, !data.isEmpty {
                    if remoteReady { sendToRemote(data) } else { pending.append(data) }
                }
                if done || err != nil { client.cancel(); remote.cancel() } else { readClient() }
            }
        }
        readClient()
    }

    private func pump(from: NWConnection, to: NWConnection) {
        from.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, done, err in
            if let data, !data.isEmpty {
                to.send(content: data, completion: .contentProcessed { e in
                    if e == nil && !done && err == nil { self.pump(from: from, to: to) }
                    else { from.cancel(); to.cancel() }
                })
            } else { from.cancel(); to.cancel() }
        }
    }
}
