// Copyright 2026 Wayne W Bishop. All rights reserved.
//
//
// Licensed under the Apache License, Version 2.0 (the "License"); you may not use this
// file except in compliance with the License. You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software distributed under
// the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF
// ANY KIND, either express or implied. See the License for the specific language governing
// permissions and limitations under the License.

import Foundation

/// Carries MCP messages over stdin and stdout for the local server.
///
/// Each message is one line of UTF-8 JSON. The transport splits incoming bytes on line
/// feeds, passes each complete line to one ``MCPSession``, and writes each reply as its
/// own line. Encoded JSON fits on one line even when a string contains line breaks.
///
/// A line longer than ``maximumMessageBytes`` is dropped without being buffered whole,
/// and the host receives a JSON-RPC error in its place. The next line is read as usual.
struct MCPStdioTransport: Sendable {
    /// The largest message the transport buffers by default: 16 MiB.
    ///
    /// The largest inputs any tool accepts fit well within it.
    static let defaultMaximumMessageBytes = 16 * 1_024 * 1_024

    /// The largest message, in bytes, that the transport buffers.
    let maximumMessageBytes: Int

    /// The protocol state for the one session this process serves.
    private var session = MCPSession()

    /// Creates a transport with a limit on the size of one incoming message.
    /// - Parameter maximumMessageBytes: The largest message to buffer, in bytes.
    init(maximumMessageBytes: Int = MCPStdioTransport.defaultMaximumMessageBytes) {
        self.maximumMessageBytes = max(1, maximumMessageBytes)
    }

    /// Serves messages from stdin until the host closes it.
    ///
    /// Each calculation finishes before the loop reads the next message.
    ///
    /// - Throws: An error when a reply can't be encoded or written.
    mutating func serve() throws {
        try serve(input: .standardInput, output: .standardOutput)
    }

    /// Frames bytes on LF and writes each reply as soon as its message is complete.
    /// - Parameters:
    ///   - input: The incoming byte stream.
    ///   - output: The stream that receives JSON-RPC replies.
    /// - Throws: An error when a reply can't be encoded or written.
    mutating func serve(input: FileHandle, output: FileHandle) throws {
        var frame = Data()
        var isDiscarding = false
        while true {
            let chunk = input.availableData
            if chunk.isEmpty { break }

            var remaining = chunk[...]
            while let newline = remaining.firstIndex(of: 0x0A) {
                let line = remaining[..<newline]
                if isDiscarding || frame.count + line.count > maximumMessageBytes {
                    try writeOversizedError(to: output)
                } else {
                    frame.append(contentsOf: line)
                    try write(frame, to: output)
                }
                frame.removeAll(keepingCapacity: true)
                isDiscarding = false
                remaining = remaining[remaining.index(after: newline)...]
            }
            if isDiscarding { continue }
            if frame.count + remaining.count > maximumMessageBytes {
                // Stop buffering, and skip the rest of this message up to its line feed.
                frame.removeAll()
                isDiscarding = true
            } else {
                frame.append(contentsOf: remaining)
            }
        }
        if isDiscarding {
            try writeOversizedError(to: output)
        } else if !frame.isEmpty {
            try write(frame, to: output)
        }
    }

    /// Passes one message to the session and writes the reply, when there is one.
    private mutating func write(_ frame: Data, to output: FileHandle) throws {
        guard let reply = try session.respond(to: frame) else { return }
        try writeLine(reply, to: output)
    }

    /// Writes the error that replaces a message over the size limit.
    private func writeOversizedError(to output: FileHandle) throws {
        let megabytes = maximumMessageBytes / (1_024 * 1_024)
        let limit = megabytes > 0 ? "\(megabytes) MiB" : "\(maximumMessageBytes) bytes"
        let reply = try MCPSession.encodedError(code: -32600, message: "Message exceeds the \(limit) limit")
        try writeLine(reply, to: output)
    }

    /// Writes one encoded reply followed by a line feed.
    private func writeLine(_ reply: Data, to output: FileHandle) throws {
        var line = reply
        line.append(0x0A)
        try output.write(contentsOf: line)
    }
}
