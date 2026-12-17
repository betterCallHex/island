import AppKit

/// Music and Spotify announce every play, pause and track change with a distributed
/// notification, so the playing track costs nothing while idle. A player already running at
/// launch is asked once for its track, since it announces nothing until the next change. The
/// notification carries the title and artist; the album art is asked of the player once per
/// track through `osascript`, off the main thread.
@MainActor
final class NowPlaying {
    struct Player: Sendable {
        var notification: String
        var tint: String
        var app: String
        var name: String
        var bundleIdentifier: String
        /// The event class of its scripting dictionary's transport commands (`sdef`).
        var suite: String
    }

    nonisolated static let id = "now-playing"
    nonisolated static let pausedLinger = 300.0
    /// A playing track holds the island over sessions that are only working; a paused one
    /// sinks below everything.
    nonisolated static let playingPriority = 1
    nonisolated static let pausedPriority = -1
    nonisolated static let players = [
        Player(
            notification: "com.apple.Music.playerInfo",
            tint: "pink",
            app: "/System/Applications/Music.app",
            name: "Music",
            bundleIdentifier: "com.apple.Music",
            suite: "hook"
        ),
        Player(
            notification: "com.spotify.client.PlaybackStateChanged",
            tint: "green",
            app: "/Applications/Spotify.app",
            name: "Spotify",
            bundleIdentifier: "com.spotify.client",
            suite: "spfy"
        ),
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
        for player in Self.players where !NSRunningApplication.runningApplications(withBundleIdentifier: player.bundleIdentifier).isEmpty {
            Self.run(Self.stateQuery(player: player)) { [weak self] reply in
                guard let self, self.shown == nil, let info = reply.flatMap(Self.info(fromState:)) else { return }
                self.received(Self.activity(from: info, player: player), track: Self.track(from: info), player: player)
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

    /// Sends a transport command to the player that last reported as a raw Apple Event that
    /// expects no reply, so a click costs no process launch and never waits on the player. A
    /// play/pause shows at once; the player's notification confirms it.
    func send(_ control: MediaControl) {
        guard let player else { return }
        _ = try? Self.event(control, player: player).sendEvent(options: .noReply, timeout: TimeInterval(kAEDefaultTimeout))
        guard control == .playPause, let shown else { return }
        let toggled = Self.toggled(shown)
        self.shown = toggled
        update(toggled)
    }

    nonisolated static func event(_ control: MediaControl, player: Player) -> NSAppleEventDescriptor {
        let command = switch control {
        case .playPause: "PlPs"
        case .next: "Next"
        }
        return NSAppleEventDescriptor(
            eventClass: NSHFSTypeCodeFromFileType("'\(player.suite)'"),
            eventID: NSHFSTypeCodeFromFileType("'\(command)'"),
            targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: player.bundleIdentifier),
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
    }

    nonisolated static func toggled(_ activity: Activity) -> Activity {
        var toggled = activity
        let playing = activity.wave != true
        toggled.wave = playing
        toggled.priority = playing ? playingPriority : pausedPriority
        toggled.ttl = playing ? 0 : pausedLinger
        return toggled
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
        }
        if let art {
            activity.icon = art.path
            activity.tint = art.tint
        }
        shown = activity
        update(activity)
        if art == nil {
            askForArt(player, track: track)
        }
    }

    /// The notification carries no art. Music hands it over as data; Spotify gives a URL, which
    /// is fetched once per track.
    private func askForArt(_ player: Player, track: String?) {
        let path = Self.artDirectory.appending(path: "\(UUID().uuidString).art").path
        try? FileManager.default.createDirectory(at: Self.artDirectory, withIntermediateDirectories: true)
        Self.run(Self.query(player: player, artPath: path)) { [weak self] reply in
            guard let self, track == self.track, var activity = self.shown, let reply else {
                try? FileManager.default.removeItem(atPath: path)
                return
            }
            let answer = Self.answer(reply)
            if answer.wroteArt {
                self.adopt(art: path, into: &activity)
                self.shown = activity
                self.update(activity)
                return
            }
            guard let url = answer.artURL else { return }
            Self.download(url, to: path) { [weak self] saved in
                guard let self, saved, track == self.track, var activity = self.shown else {
                    try? FileManager.default.removeItem(atPath: path)
                    return
                }
                self.adopt(art: path, into: &activity)
                self.shown = activity
                self.update(activity)
            }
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

    /// One AppleScript that prints `written` when it saved Music's art to `artPath`, or
    /// Spotify's art URL.
    nonisolated static func query(player: Player, artPath: String) -> String {
        let name = player.name
        var lines = [
            "set a to \"\"",
            "tell application \"\(name)\"",
            "if player state is stopped then return \"\"",
            name == "Spotify"
                ? "try\nset a to artwork url of current track\nend try"
                : "try\nset d to raw data of artwork 1 of current track\nset a to \"written\"\nend try",
            "end tell",
        ]
        if name != "Spotify" {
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
        lines.append("return a")
        return lines.joined(separator: "\n")
    }

    /// One AppleScript that prints the player's state and current track, one per line, in the
    /// fields its notification carries.
    nonisolated static func stateQuery(player: Player) -> String {
        let id = player.name == "Spotify" ? " & linefeed & (id of t)" : ""
        return """
            tell application "\(player.name)"
            if player state is stopped then return ""
            set t to current track
            return (player state as string) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t)\(id)
            end tell
            """
    }

    /// The reply arrives trimmed, so trailing fields left empty (an album, an artist) are missing.
    nonisolated static func info(fromState reply: String) -> [AnyHashable: Any]? {
        let lines = reply.components(separatedBy: "\n")
        guard lines.count >= 2 else { return nil }
        let keys = ["Player State", "Name", "Artist", "Album", "Track ID"]
        var info = Dictionary(uniqueKeysWithValues: zip(keys, lines).map { (AnyHashable($0), $1 as Any) })
        info["Player State"] = lines[0].capitalized
        return info
    }

    nonisolated static func answer(_ reply: String) -> (wroteArt: Bool, artURL: URL?) {
        let url = URL(string: reply).flatMap { $0.scheme == "https" ? $0 : nil }
        return (reply == "written", url)
    }

    nonisolated static func activity(from info: [AnyHashable: Any], player: Player) -> Activity? {
        guard let state = info["Player State"] as? String, state != "Stopped",
              let song = (info["Name"] as? String)?.nonEmpty
        else { return nil }
        let isPlaying = state == "Playing"
        return Activity(
            id: id,
            icon: "music.note",
            tint: player.tint,
            title: song,
            subtitle: info["Artist"] as? String ?? "",
            wave: isPlaying,
            priority: isPlaying ? playingPriority : pausedPriority,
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
