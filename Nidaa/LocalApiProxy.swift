import Foundation
import Network

/// Local TCP reverse-proxy → remote Nidaa HTTP API.
/// WKWebView loads http://localhost:PORT so getUserMedia is a secure context (iOS).
/// Does not modify the remote server — client-side only.
final class LocalApiProxy {
    static let shared = LocalApiProxy()

    private let remoteHost = "5.129.232.224"
    private let remotePort: NWEndpoint.Port = 8787
    private var listener: NWListener?
    private(set) var localPort: UInt16 = 0
    private let queue = DispatchQueue(label: "nidaa.local.proxy")
    private var startContinuations: [(Result<UInt16, Error>) -> Void] = []
    private var startFinished = false

    private init() {}

    func start(completion: @escaping (Result<UInt16, Error>) -> Void) {
        queue.async {
            if self.localPort > 0 {
                completion(.success(self.localPort))
                return
            }
            self.startContinuations.append(completion)
            if self.listener != nil { return }

            do {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                let listener = try NWListener(using: params, on: .any)
                self.listener = listener

                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        if let p = listener.port?.rawValue {
                            self.finishStart(.success(p))
                        } else {
                            self.finishStart(.failure(ProxyError.noPort))
                        }
                    case .failed(let err):
                        self.finishStart(.failure(err))
                    default:
                        break
                    }
                }

                listener.newConnectionHandler = { [weak self] conn in
                    self?.pipe(client: conn)
                }
                listener.start(queue: self.queue)
            } catch {
                self.finishStart(.failure(error))
            }
        }
    }

    private func finishStart(_ result: Result<UInt16, Error>) {
        guard !startFinished else { return }
        startFinished = true
        if case .success(let p) = result {
            localPort = p
        }
        let cbs = startContinuations
        startContinuations.removeAll()
        cbs.forEach { $0(result) }
    }

    private func pipe(client: NWConnection) {
        let remote = NWConnection(
            host: NWEndpoint.Host(remoteHost),
            port: remotePort,
            using: .tcp
        )

        client.stateUpdateHandler = { state in
            if case .failed = state { client.cancel(); remote.cancel() }
            if case .cancelled = state { remote.cancel() }
        }
        remote.stateUpdateHandler = { state in
            if case .failed = state { remote.cancel(); client.cancel() }
            if case .cancelled = state { client.cancel() }
            if case .ready = state {
                self.pump(from: client, to: remote)
                self.pump(from: remote, to: client)
            }
        }

        client.start(queue: queue)
        remote.start(queue: queue)
    }

    private func pump(from: NWConnection, to: NWConnection) {
        from.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
            if let data, !data.isEmpty {
                to.send(content: data, completion: .contentProcessed { sendErr in
                    if sendErr == nil && !isComplete && error == nil {
                        self.pump(from: from, to: to)
                    } else {
                        from.cancel()
                        to.cancel()
                    }
                })
            } else {
                from.cancel()
                to.cancel()
            }
        }
    }

    enum ProxyError: Error {
        case noPort
    }
}
