import Foundation

@MainActor
final class SocketServer {
    private struct Connection {
        var source: any DispatchSourceRead
        var buffer: [UInt8] = []
    }

    private static let newline = UInt8(ascii: "\n")

    private let path: String
    private let respond: (Data) -> Data
    private var listener: (any DispatchSourceRead)?
    private var connections: [Int32: Connection] = [:]

    init(path: String, respond: @escaping (Data) -> Data) {
        self.path = path
        self.respond = respond
    }

    func start() throws {
        let descriptor = try UnixSocket.listen(path)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.acceptPending(descriptor) }
        }
        source.resume()
        listener = source
    }

    private func acceptPending(_ listener: Int32) {
        while case let client = accept(listener, nil, nil), client >= 0 {
            UnixSocket.makeNonBlocking(client)
            UnixSocket.ignoreBrokenPipes(client)
            let source = DispatchSource.makeReadSource(fileDescriptor: client, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.receive(client) }
            }
            source.setCancelHandler { close(client) }
            connections[client] = Connection(source: source)
            source.resume()
        }
    }

    private func receive(_ client: Int32) {
        var chunk = [UInt8](repeating: 0, count: 16_384)
        let count = read(client, &chunk, chunk.count)
        guard count > 0 else {
            if count < 0, errno == EAGAIN { return }
            finish(client)
            return
        }
        connections[client]?.buffer.append(contentsOf: chunk[..<count])
        while let line = nextLine(client) {
            reply(to: client, line)
        }
    }

    private func nextLine(_ client: Int32) -> [UInt8]? {
        guard let buffer = connections[client]?.buffer,
              let end = buffer.firstIndex(of: Self.newline)
        else { return nil }
        connections[client]?.buffer.removeSubrange(...end)
        return Array(buffer[..<end])
    }

    private func finish(_ client: Int32) {
        if let rest = connections[client]?.buffer, !rest.isEmpty {
            reply(to: client, rest)
        }
        connections.removeValue(forKey: client)?.source.cancel()
    }

    private func reply(to client: Int32, _ line: [UInt8]) {
        guard line.contains(where: { $0 > 32 }) else { return }
        var answer = respond(Data(line))
        answer.append(Self.newline)
        _ = answer.withUnsafeBytes { write(client, $0.baseAddress, $0.count) }
    }
}
