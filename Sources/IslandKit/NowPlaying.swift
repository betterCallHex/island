import Foundation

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

    private let update: (Activity?) -> Void
    private var observers: [any NSObjectProtocol] = []
    private var player: Player?

    init(update: @escaping (Activity?) -> Void) {
        self.update = update
    }

    func start() {
        guard observers.isEmpty else { return }
        observers = Self.players.map { player in
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(player.notification),
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let activity = Self.activity(from: notification.userInfo ?? [:], player: player)
                MainActor.assumeIsolated {
                    self?.player = player
                    self?.update(activity)
                }
            }
        }
    }

    func stop() {
        for observer in observers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        observers.removeAll()
    }

    /// Sends a transport command to the player that last reported, the way the iOS Music Live
    /// Activity's buttons do. It runs only on a click, through `osascript` so the island never
    /// waits on the player; the first one asks for permission to control it.
    func send(_ control: MediaControl) {
        guard let player else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", Self.script(control, player: player)]
        try? process.run()
    }

    nonisolated static func script(_ control: MediaControl, player: Player) -> String {
        let command = switch control {
        case .previous: "previous track"
        case .playPause: "playpause"
        case .next: "next track"
        }
        return "tell application \"\(player.name)\" to \(command)"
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
            priority: -1,
            ttl: isPlaying ? 0 : pausedLinger,
            open: player.app
        )
    }
}
