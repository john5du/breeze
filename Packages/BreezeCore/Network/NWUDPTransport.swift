import Foundation
import Network

/// 单播 UDP。不广播、不绑定固定本地端口。
public final class NWUDPTransport: UDPTransport, @unchecked Sendable {
    private let queue = DispatchQueue(label: "breeze.nwudp")
    private let makeConnection: @Sendable () -> any UDPConnection
    private var connection: (any UDPConnection)?
    private var generation: UInt64 = 0

    public convenience init(host: String, port: UInt16 = Broadlink.defaultPort) {
        let endpointHost = NWEndpoint.Host(host)
        let endpointPort = NWEndpoint.Port(rawValue: port) ?? 80
        self.init {
            NWConnection(host: endpointHost, port: endpointPort, using: .udp)
        }
    }

    init(makeConnection: @escaping @Sendable () -> any UDPConnection) {
        self.makeConnection = makeConnection
    }

    deinit {
        connection?.cancel()
    }

    public func send(_ datagram: Data, timeout: Duration) async throws -> Data {
        let gate = ResumeGate<Data>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                gate.arm(continuation)
                self.queue.async {
                    self.sendOnQueue(datagram, timeout: timeout, gate: gate)
                }
            }
        } onCancel: {
            self.queue.async {
                // 取消后丢掉还挂着的接收，避免迟到的旧包被下一次发送读走。
                guard gate.fail(CancellationError()) else { return }
                self.closeConnection()
            }
        }
    }

    private func sendOnQueue(_ datagram: Data, timeout: Duration, gate: ResumeGate<Data>) {
        guard !gate.isFinished else { return }
        let current = connectionForSend()
        let generation = generation
        current.sendDatagram(datagram) { error in
            guard generation == self.generation, !gate.isFinished else { return }
            if let error {
                self.failRequest(error, gate: gate, generation: generation)
                return
            }
            current.receiveDatagram { data, error in
                guard generation == self.generation, !gate.isFinished else { return }
                if let error {
                    self.failRequest(error, gate: gate, generation: generation)
                    return
                }
                guard let data else {
                    gate.fail(BreezeError.emptyResponse)
                    return
                }
                gate.succeed(data)
            }
        }
        let milliseconds = Self.milliseconds(timeout)
        queue.asyncAfter(deadline: .now() + .milliseconds(milliseconds)) { [weak self] in
            self?.failRequest(BreezeError.timeout, gate: gate, generation: generation)
        }
    }

    private func connectionForSend() -> any UDPConnection {
        if let connection {
            switch connection.state {
            case .failed, .cancelled:
                // iOS 挂起 App 后，先前的连接可能已失效。
                closeConnection()
            default:
                return connection
            }
        }
        let freshConnection = makeConnection()
        connection = freshConnection
        freshConnection.start(queue: queue)
        return freshConnection
    }

    private func failRequest(_ error: Error, gate: ResumeGate<Data>, generation: UInt64) {
        guard gate.fail(error), generation == self.generation else { return }
        closeConnection()
    }

    /// 丢弃失效连接和它挂着的接收，下次发送时再创建连接。
    private func closeConnection() {
        generation &+= 1
        connection?.cancel()
        connection = nil
    }

    private static func milliseconds(_ timeout: Duration) -> Int {
        let parts = timeout.components
        let value = parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000
        return Int(max(0, value))
    }
}

/// 发送和接收的回调在 `start(queue:)` 指定的队列上执行。
protocol UDPConnection: Sendable {
    var state: NWConnection.State { get }
    func start(queue: DispatchQueue)
    func cancel()
    func sendDatagram(_ datagram: Data, completion: @escaping @Sendable (NWError?) -> Void)
    func receiveDatagram(completion: @escaping @Sendable (Data?, NWError?) -> Void)
}

extension NWConnection: UDPConnection {
    func sendDatagram(_ datagram: Data, completion: @escaping @Sendable (NWError?) -> Void) {
        send(content: datagram, completion: .contentProcessed(completion))
    }

    func receiveDatagram(completion: @escaping @Sendable (Data?, NWError?) -> Void) {
        receiveMessage { data, _, _, error in completion(data, error) }
    }
}

private final class ResumeGate<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var finished = false

    func arm(_ continuation: CheckedContinuation<T, Error>) {
        lock.lock()
        if finished {
            lock.unlock()
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    var isFinished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }

    @discardableResult
    func succeed(_ value: T) -> Bool {
        resume(.success(value))
    }

    @discardableResult
    func fail(_ error: Error) -> Bool {
        resume(.failure(error))
    }

    private func resume(_ result: Result<T, Error>) -> Bool {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return false
        }
        finished = true
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
        return true
    }
}
