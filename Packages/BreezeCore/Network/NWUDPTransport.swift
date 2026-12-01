import Foundation
import Network

/// 单播 UDP。不广播、不绑定固定本地端口。
public final class NWUDPTransport: UDPTransport, @unchecked Sendable {
    private let queue = DispatchQueue(label: "breeze.nwudp")
    private let host: NWEndpoint.Host
    private let port: NWEndpoint.Port
    private var connection: NWConnection
    private var generation: UInt64 = 0

    public init(host: String, port: UInt16 = Broadlink.defaultPort) {
        self.host = NWEndpoint.Host(host)
        self.port = NWEndpoint.Port(rawValue: port) ?? 80
        connection = NWConnection(host: self.host, port: self.port, using: .udp)
        connection.start(queue: queue)
    }

    deinit {
        connection.cancel()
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
                self.reopen()
            }
        }
    }

    private func sendOnQueue(_ datagram: Data, timeout: Duration, gate: ResumeGate<Data>) {
        guard !gate.isFinished else { return }
        let current = connection
        let generation = generation
        current.send(content: datagram, completion: .contentProcessed { error in
            if let error {
                gate.fail(error)
                return
            }
            current.receiveMessage { data, _, _, error in
                guard generation == self.generation else { return }
                if let error {
                    gate.fail(error)
                    return
                }
                guard let data else {
                    gate.fail(BreezeError.emptyResponse)
                    return
                }
                gate.succeed(data)
            }
        })
        let milliseconds = Self.milliseconds(timeout)
        queue.asyncAfter(deadline: .now() + .milliseconds(milliseconds)) { [weak self] in
            guard gate.fail(BreezeError.timeout) else { return }
            self?.reopen()
        }
    }

    /// 超时后丢掉还挂着的接收，避免迟到的旧包被下一次发送读走。
    private func reopen() {
        generation &+= 1
        connection.cancel()
        let replacement = NWConnection(host: host, port: port, using: .udp)
        replacement.start(queue: queue)
        connection = replacement
    }

    private static func milliseconds(_ timeout: Duration) -> Int {
        let parts = timeout.components
        let value = parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000
        return Int(max(0, value))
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
