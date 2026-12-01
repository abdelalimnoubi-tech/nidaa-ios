import Foundation
import Network

/// Local TCP reverse-proxy → remote Nidaa HTTP API (client-only, no server edits).
final class LocalApiProxy {
    static let shared = LocalApiProxy()

    private let remoteHost = "5.129.232.224"
    private let remotePort: NWEndpoint.Port = 8787
    /// Port fixe — plus fiable que `.any` sur device.
    private let listenPort: NWEndpoint.Port = 18787
    private var listener: NWListener?
    private(set) var localPort: UInt16 = 0
    private let queue = DispatchQueue(label: "nidaa.local.proxy")
    private var startContinuations: [(Result<UInt16, Error>) -> Void] = []
    private var startFinished = false

    private init() {}

    func start(completion: @escaping (Result<UInt16, Error>) -> Void) {
        queue.async {
            if self.localPort > 0 {
                DispatchQueue.main.async { completion(.success(self.localPort)) }
                return
            }
            self.startContinuations.append(completion)
            if self.listener != nil { return }

            do {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                params.requiredLocalEndpoint = NWEndpoint.hostPort(
                    host: "127.0.0.1",
                    port: self.listenPort
                )
                let listener = try NWListener(using: params, on: self.listenPort)
                self.listener = listener

                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.finishStart(.success(self.listenPort.rawValue))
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
        DispatchQueue.main.async {
            cbs.forEach { $0(result) }
        }
    }

    private func pipe(client: NWConnection) {
        let remote = NWConnection(
            host: NWEndpoint.Host(remoteHost),
            port: remotePort,
            using: .tcp
        )

        // Buffer client data until remote is ready
        var pending: [Data] = []
        var remoteReady = false

        func flushPending() {
            guard remoteReady else { return }
            for chunk in pending {
                remote.send(content: chunk, completion: .contentProcessed { _ in })
            }
            pending.removeAll()
        }

        client.stateUpdateHandler = { state in
            if case .failed = state { client.cancel(); remote.cancel() }
            if case .cancelled = state { remote.cancel() }
        }
        remote.stateUpdateHandler = { state in
            if case .failed = state { remote.cancel(); client.cancel() }
            if case .cancelled = state { client.cancel() }
            if case .ready = state {
                remoteReady = true
                flushPending()
                self.pump(from: remote, to: client)
            }
        }

        client.start(queue: queue)
        remote.start(queue: queue)

        // Read client → remote (queue until remote ready)
        func readClient() {
            client.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    if remoteReady {
                        remote.send(content: data, completion: .contentProcessed { _ in
                            if !isComplete && error == nil { readClient() }
                        })
                    } else {
                        pending.append(data)
                        if !isComplete && error == nil { readClient() }
                    }
                } else if isComplete || error != nil {
                    client.cancel()
                    remote.cancel()
                } else {
                    readClient()
                }
            }
        }
        readClient()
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
}
