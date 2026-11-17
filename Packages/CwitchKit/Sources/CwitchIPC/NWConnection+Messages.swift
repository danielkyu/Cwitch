//
//  NWConnection+Messages.swift
//  CwitchIPC
//
//  Created by Daniel on 11/16/26.
//

import Foundation
import Network

/// Errors from exchanging messages over a connection.
public enum MessageError: Error, Sendable {
    /// The other side closed the connection before sending a complete message.
    case connectionClosed
    /// A message exceeded ``NWConnection/maximumMessageSize``.
    case messageTooLarge
}

extension NWConnection {
    /// The largest message either side will accept, in bytes.
    public static let maximumMessageSize = 16 * 1024 * 1024

    /// Starts the connection and waits until it's ready.
    ///
    /// - Throws: The connection's error if it fails or can't be established,
    ///   for example because nothing is listening on the socket.
    public func startAndWaitUntilReady(on queue: DispatchQueue) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.stateUpdateHandler = nil
                    continuation.resume()
                case .waiting(let error), .failed(let error):
                    self?.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                case .cancelled:
                    self?.stateUpdateHandler = nil
                    continuation.resume(throwing: MessageError.connectionClosed)
                default:
                    break
                }
            }
            start(queue: queue)
        }
    }

    /// Sends `message` as one line of JSON.
    ///
    /// Messages are newline-delimited; JSON escapes newlines inside strings, so
    /// each message is exactly one line.
    public func sendMessage<Message: Encodable>(_ message: Message) async throws {
        var data = try JSONEncoder().encode(message)
        data.append(UInt8(ascii: "\n"))

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    /// Receives one line of JSON and decodes it as `Message`.
    ///
    /// Each connection carries a single message in each direction, so anything
    /// after the first newline is ignored.
    public func receiveMessage<Message: Decodable>(_ type: Message.Type) async throws -> Message {
        var buffer = Data()
        while true {
            let (chunk, isComplete) = try await receiveChunk()
            if let chunk {
                buffer.append(chunk)
            }
            if let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                return try JSONDecoder().decode(Message.self, from: buffer[..<newline])
            }
            guard !isComplete else { throw MessageError.connectionClosed }
            guard buffer.count <= Self.maximumMessageSize else { throw MessageError.messageTooLarge }
        }
    }

    private func receiveChunk() async throws -> (Data?, Bool) {
        try await withCheckedThrowingContinuation { continuation in
            receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (data, isComplete))
                }
            }
        }
    }
}
