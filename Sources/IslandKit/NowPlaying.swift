import AppKit

/// Music and Spotify announce every play, pause and track change with a distributed
/// notification, so the playing track costs nothing while idle. The notification carries the
/// title, artist and length (Spotify also the position); the album art, and Music's position,
/// are asked of the player once per notification through `osascript`, off the main thread.
@MainActor
final class NowPlaying {
    struct Player: Sendable {
        var notification: String
        var tint: String
        var app: String
        var name: String
    }

    nonisolated static let id = "now-playing"
    nonisolated static let pausedLinger = 300.0
    nonisolated static let players = [
        Player(notification: "com.apple.Music.playerInfo", tint: "pink", app: "/System/Applications/Music.app", name: "Music"),
        Player(notification: "com.spotify.client.PlaybackStateChanged", tint: "green", app: "/Applications/Spotify.app", name: "Spotify"),
    ]
    nonisolated static let artDirectory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appending(path: "Island", directoryHint: .isDirectory)

    private let update: (Activity?) -> Void
    private var observers: [any NSObjectProtocol] = []
    private var player: Player?
    private var track: String?
    private var art: (path: String, tint: String)?
    private var shown: Activity?

    init(update: @escaping (Activity?) -> Void) {
        self.update = update
    }

    func start() {
        guard observers.isEmpty else { return }
        try? FileManager.default.removeItem(at: Self.artDirectory)
        observers = Self.players.map { player in
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(player.notification),
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let info = notification.userInfo ?? [:]
                let activity = Self.activity(from: info, player: player)
                let track = Self.track(from: info)
                MainActor.assumeIsolated {
                    self?.received(activity, track: track, player: player)
                }
            }
        }
    }

    func stop() {
        for observer in observers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        observers.removeAll()
        forget()
    }

    /// Sends a transport command to the player that last reported, the way the iOS Now Playing
    /// buttons do. It runs only on a click, through `osascript` so the island never waits on the
    /// player; the first one asks for permission to control it.
    func send(_ control: MediaControl) {
        guard let player else { return }
        Self.run(Self.script(control, player: player)) { _ in }
    }

    private func received(_ activity: Activity?, track: String?, player: Player) {
        self.player = player
        guard var activity else {
            forget()
            update(nil)
            return
        }
        if track != self.track {
            forget()
            self.track = track
            if activity.elapsed == nil {
                activity.elapsed = 0
            }
        }
        if let art {
            activity.icon = art.path
            activity.tint = art.tint
        }
        shown = activity
        update(activity)
        ask(player, track: track, needsArt: art == nil, needsPosition: activity.elapsed == nil || player.name == "Music")
    }

    /// Asks the player for what its notification leaves out: the art for a new track, and
    /// Music's position. Spotify gives a URL for its art, which is fetched once per track.
    private func ask(_ player: Player, track: String?, needsArt: Bool, needsPosition: Bool) {
        let path = Self.artDirectory.appending(path: "\(UUID().uuidString).art").path
        guard let script = Self.query(player: player, artPath: needsArt ? path : nil, position: needsPosition) else { return }
        if needsArt {
            try? FileManager.default.createDirectory(at: Self.artDirectory, withIntermediateDirectories: true)
        }
        Self.run(script) { [weak self] reply in
            guard let self, track == self.track, var activity = self.shown, let reply else {
                try? FileManager.default.removeItem(atPath: path)
                return
            }
            let answer = Self.answer(reply)
            // Without a fresh position the island keeps running the one it has.
            activity.elapsed = answer.position
            if answer.wroteArt {
                self.adopt(art: path, into: &activity)
            } else if let url = answer.artURL {
                Self.download(url, to: path) { [weak self] saved in
                    guard let self, saved, track == self.track, var activity = self.shown else {
                        try? FileManager.default.removeItem(atPath: path)
                        return
                    }
                    activity.elapsed = nil
                    self.adopt(art: path, into: &activity)
                    self.shown = activity
                    self.update(activity)
                }
            }
            self.shown = activity
            self.update(activity)
        }
    }

    private func adopt(art path: String, into activity: inout Activity) {
        let tint = Artwork.accent(ofFile: path) ?? activity.tint ?? "white"
        art = (path, tint)
        activity.icon = path
        activity.tint = tint
    }

    private func forget() {
        if let path = art?.path {
            try? FileManager.default.removeItem(atPath: path)
        }
        art = nil
        track = nil
        shown = nil
    }

    nonisolated static func script(_ control: MediaControl, player: Player) -> String {
        let command = switch control {
        case .previous: "previous track"
        case .playPause: "playpause"
        case .next: "next track"
        }
        return "tell application \"\(player.name)\" to \(command)"
    }

    /// One AppleScript that prints `position|art`: the position in seconds, and `written` when
    /// it saved Music's art to `artPath`, or Spotify's art URL.
    nonisolated static func query(player: Player, artPath: String?, position: Bool) -> String? {
        guard artPath != nil || position else { return nil }
        let name = player.name
        var lines = [
            "set p to \"\"",
            "set a to \"\"",
            "tell application \"\(name)\"",
            "if player state is stopped then return \"\"",
        ]
        if position {
            lines.append("set p to player position as text")
        }
        if artPath != nil {
            lines.append(
                name == "Spotify"
                    ? "try\nset a to artwork url of current track\nend try"
                    : "try\nset d to raw data of artwork 1 of current track\nset a to \"written\"\nend try"
            )
        }
        lines.append("end tell")
        if let artPath, name != "Spotify" {
            // The file is written outside the tell block: Music may not open files for us.
            lines.append(
                """
                if a is "written" then
                set f to open for access (POSIX file "\(artPath)") with write permission
                set eof f to 0
                write d to f
                close access f
                end if
                """
            )
        }
        lines.append("return p & \"|\" & a")
        return lines.joined(separator: "\n")
    }

    /// Reads `query`'s reply. AppleScript writes the position with the user's decimal separator.
    nonisolated static func answer(_ reply: String) -> (position: Double?, wroteArt: Bool, artURL: URL?) {
        let parts = reply.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let position = parts.first.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        let art = parts.count > 1 ? parts[1] : ""
        let url = URL(string: art).flatMap { $0.scheme == "https" ? $0 : nil }
        return (position, art == "written", url)
    }

    nonisolated static func activity(from info: [AnyHashable: Any], player: Player) -> Activity? {
        guard let state = info["Player State"] as? String, state != "Stopped",
              let song = (info["Name"] as? String)?.nonEmpty
        else { return nil }
        let isPlaying = state == "Playing"
        let milliseconds = (info["Total Time"] as? NSNumber) ?? (info["Duration"] as? NSNumber)
        return Activity(
            id: id,
            icon: "music.note",
            tint: player.tint,
            title: song,
            subtitle: info["Artist"] as? String ?? "",
            wave: isPlaying,
            elapsed: (info["Playback Position"] as? NSNumber)?.doubleValue,
            duration: milliseconds.map { $0.doubleValue / 1000 },
            priority: -1,
            ttl: isPlaying ? 0 : pausedLinger,
            open: player.app
        )
    }

    /// What identifies the track across play and pause, to fetch its art once.
    nonisolated static func track(from info: [AnyHashable: Any]) -> String? {
        if let id = info["Track ID"] as? String { return id }
        if let id = info["PersistentID"] as? NSNumber { return id.stringValue }
        let parts = ["Name", "Artist", "Album"].compactMap { info[$0] as? String }
        return parts.isEmpty ? nil : parts.joined(separator: "\u{1F}")
    }

    private static func run(_ script: String, then done: @escaping @MainActor @Sendable (String?) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let reader = output.fileHandleForReading
        process.terminationHandler = { process in
            let data = reader.readDataToEndOfFile()
            let reply = process.terminationStatus == 0
                ? String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                : nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated { done(reply) }
            }
        }
        do {
            try process.run()
        } catch {
            done(nil)
        }
    }

    private static func download(_ url: URL, to path: String, then done: @escaping @MainActor @Sendable (Bool) -> Void) {
        URLSession.shared.dataTask(with: url) { data, _, _ in
            let saved = data.map { data in
                (try? FileManager.default.createDirectory(at: NowPlaying.artDirectory, withIntermediateDirectories: true)) != nil
                    && (try? data.write(to: URL(fileURLWithPath: path))) != nil
            } ?? false
            DispatchQueue.main.async {
                MainActor.assumeIsolated { done(saved) }
            }
        }.resume()
    }
}
