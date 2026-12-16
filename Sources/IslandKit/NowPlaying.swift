import Foundation

@MainActor
final class NowPlaying {
    struct Player: Sendable {
        var notification: String
        var tint: String
        var app: String
    }

    nonisolated static let id = "now-playing"
    nonisolated static let pausedLinger = 300.0
    nonisolated static let players = [
        Player(notification: "com.apple.Music.playerInfo", tint: "pink", app: "/System/Applications/Music.app"),
        Player(notification: "com.spotify.client.PlaybackStateChanged", tint: "green", app: "/Applications/Spotify.app"),
    ]

    private let update: (Activity?) -> Void
    private var observers: [any NSObjectProtocol] = []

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
                MainActor.assumeIsolated { self?.update(activity) }
            }
        }
    }

    func stop() {
        for observer in observers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        observers.removeAll()
    }

    nonisolated static func activity(from info: [AnyHashable: Any], player: Player) -> Activity? {
        guard let state = info["Player State"] as? String, state != "Stopped",
              let song = (info["Name"] as? String)?.nonEmpty
        else { return nil }
        let isPlaying = state == "Playing"
        return Activity(
            id: id,
            icon: isPlaying ? "music.note" : "pause.fill",
            tint: player.tint,
            title: song,
            subtitle: info["Artist"] as? String ?? "",
            priority: -1,
            ttl: isPlaying ? 0 : pausedLinger,
            open: player.app
        )
    }
}
