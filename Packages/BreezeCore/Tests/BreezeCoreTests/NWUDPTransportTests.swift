import Foundation
import Network
import os
import XCTest
@testable import BreezeCore

final class NWUDPTransportTests: XCTestCase {
    func testReplacesConnectionThatFailedWhileIdle() async throws {
        let original = StubUDPConnection(reply: Data([1]))
        let replacement = StubUDPConnection(reply: Data([2]))
        let transport = makeTransport(original, replacement)

        let first = try await transport.send(Data([0]), timeout: .seconds(1))
        XCTAssertEqual(first, Data([1]))
        original.setState(.failed(.posix(.ENOTCONN)))

        let second = try await transport.send(Data([0]), timeout: .seconds(1))
        XCTAssertEqual(second, Data([2]))
        XCTAssertEqual(original.state, .cancelled)
    }

    func testReplacesConnectionAfterSendError() async throws {
        try await assertRecovers(from: StubUDPConnection(sendError: .posix(.ENOTCONN)))
    }

    func testReplacesConnectionAfterReceiveError() async throws {
        try await assertRecovers(from: StubUDPConnection(receiveError: .posix(.ENOTCONN)))
    }

    private func assertRecovers(from original: StubUDPConnection) async throws {
        let reply = Data([1])
        let replacement = StubUDPConnection(reply: reply)
        let transport = makeTransport(original, replacement)

        do {
            _ = try await transport.send(Data([0]), timeout: .seconds(1))
            XCTFail("expected the network error from the first connection")
        } catch let error as NWError {
            XCTAssertEqual(error, .posix(.ENOTCONN))
        }

        let result = try await transport.send(Data([0]), timeout: .seconds(1))
        XCTAssertEqual(result, reply)
        XCTAssertEqual(original.state, .cancelled)
    }

    private func makeTransport(_ original: StubUDPConnection, _ replacement: StubUDPConnection) -> NWUDPTransport {
        let hasOpened = OSAllocatedUnfairLock(initialState: false)
        return NWUDPTransport {
            hasOpened.withLock { opened in
                if opened { return replacement }
                opened = true
                return original
            }
        }
    }
}

private final class StubUDPConnection: UDPConnection {
    private let currentState = OSAllocatedUnfairLock(initialState: NWConnection.State.setup)
    private let reply: Data?
    private let sendError: NWError?
    private let receiveError: NWError?

    init(reply: Data? = nil, sendError: NWError? = nil, receiveError: NWError? = nil) {
        self.reply = reply
        self.sendError = sendError
        self.receiveError = receiveError
    }

    var state: NWConnection.State { currentState.withLock { $0 } }

    func setState(_ state: NWConnection.State) {
        currentState.withLock { $0 = state }
    }

    func start(queue: DispatchQueue) { setState(.ready) }

    func cancel() { setState(.cancelled) }

    func sendDatagram(_ datagram: Data, completion: @escaping @Sendable (NWError?) -> Void) {
        completion(sendError)
    }

    func receiveDatagram(completion: @escaping @Sendable (Data?, NWError?) -> Void) {
        completion(reply, receiveError)
    }
}
