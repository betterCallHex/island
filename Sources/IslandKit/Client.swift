import Foundation

public enum Client {
    static let usage = """
    island                          run the island (normally launched as Island.app)
    island <op> [key=value ...]     send one command
    island -                        stream newline-delimited JSON commands from stdin
    island claude                   Claude Code hook: reads the hook's JSON on stdin, always exits 0

    ops:  show     upsert an activity by id; fields merge into the existing one
          dismiss  id=<id>
          clear    remove every activity
          list     print activities as JSON
          expand   pin the expanded presentation
          collapse unpin it
          reload   re-read ~/.config/island/config.json

    show fields:
      id        required; the activity's identity
      icon      SF Symbol name (hammer.fill) or an image path (/tmp/art.png)
      tint      #RRGGBB, #RRGGBBAA or red|orange|yellow|green|mint|teal|cyan|blue|indigo|purple|pink|brown|gray|white
      title     expanded headline
      subtitle  expanded secondary line
      trailing  short text right of the notch (42%, 3:12)
      progress  0...1; ring when compact, bar when expanded
      busy      true shows a spinner when there is no trailing text or progress
      wave      true shows a moving waveform on the trailing side, like Now Playing; false holds it still
      elapsed   seconds into the item; it runs on while wave is true
      duration  seconds the item lasts; with elapsed, the expanded presentation shows a scrubber and times
      priority  integer, higher wins the main slot (default 0)
      ttl       seconds until auto-dismiss; 0 cancels a pending one
      alert     true expands briefly, like an iOS Live Activity alert
      open      URL or path opened on click
      pid       process that owns the activity; it is dismissed when that process exits
      An empty value ("subtitle=") clears that field.

    examples:
      island show id=build icon=hammer.fill tint=orange title=Building subtitle=island trailing=42% progress=0.42
      island show id=build progress=1 trailing=Done ttl=3 alert=true
      island dismiss id=build
      echo '{"op":"show","id":"x","title":"Hi"}' | island -
    """

    private static let numberFields: Set = ["progress", "elapsed", "duration", "ttl", "priority", "pid"]
    private static let flagFields: Set = ["busy", "wave", "alert"]

    public static func run(_ arguments: [String]) -> Int32 {
        guard !["help", "-h", "--help"].contains(arguments[0]) else {
            print(usage)
            return 0
        }
        guard arguments != ["claude"] else { return ClaudeHook.run() }
        let line = arguments == ["-"] ? nil : command(from: arguments)
        if arguments != ["-"], line == nil {
            FileHandle.standardError.write(Data((usage + "\n").utf8))
            return 2
        }
        guard let socket = UnixSocket.connect(Paths.socket.path) else {
            FileHandle.standardError.write(Data("island is not running: open Island.app first\n".utf8))
            return 1
        }
        defer { close(socket) }
        guard let line else { return stream(to: socket) }
        return send(line, to: socket)
    }

    static func command(from arguments: [String]) -> Data? {
        var object: [String: Any] = ["op": arguments[0]]
        for pair in arguments.dropFirst() {
            guard let separator = pair.firstIndex(of: "=") else { return nil }
            let key = String(pair[..<separator])
            object[key] = typed(String(pair[pair.index(after: separator)...]), for: key)
        }
        return try? JSONSerialization.data(withJSONObject: object)
    }

    private static func typed(_ value: String, for key: String) -> Any {
        if numberFields.contains(key), let number = Double(value) { return number }
        if flagFields.contains(key), let flag = Bool(value) { return flag }
        return value
    }

    static func exchange(_ line: Data, over socket: Int32) -> Data {
        write(line + Data("\n".utf8), to: socket)
        shutdown(socket, SHUT_WR)
        return readAll(socket)
    }

    private static func send(_ line: Data, to socket: Int32) -> Int32 {
        let reply = exchange(line, over: socket)
        FileHandle.standardOutput.write(reply)
        let ok = (try? JSONSerialization.jsonObject(with: reply) as? [String: Any])?["ok"] as? Bool
        return ok == true ? 0 : 1
    }

    private static func stream(to socket: Int32) -> Int32 {
        let finished = DispatchSemaphore(value: 0)
        Thread {
            FileHandle.standardOutput.write(readAll(socket))
            finished.signal()
        }.start()
        while let line = readLine(strippingNewline: false) {
            write(Data(line.utf8), to: socket)
        }
        shutdown(socket, SHUT_WR)
        finished.wait()
        return 0
    }

    private static func write(_ data: Data, to socket: Int32) {
        data.withUnsafeBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(socket, buffer.baseAddress! + offset, buffer.count - offset)
                guard written > 0 else { return }
                offset += written
            }
        }
    }

    private static func readAll(_ socket: Int32) -> Data {
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while case let count = read(socket, &chunk, chunk.count), count > 0 {
            data.append(contentsOf: chunk[..<count])
        }
        return data
    }
}
