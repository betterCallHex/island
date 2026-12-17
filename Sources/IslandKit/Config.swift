import Foundation

struct Config: Codable, Equatable {
    var expandedWidth: CGFloat = 372
    var notchRadius: CGFloat = 9
    /// Unset keeps the compact presentation a capsule, as on iOS.
    var compactRadius: CGFloat?
    /// Concentric with the art's corners inside the margin; clamped to half the island's height.
    var expandedRadius: CGFloat = 20
    /// Critically damped: a hover carries no momentum, so nothing it opens should bounce.
    var expandResponse = 0.4
    var expandDamping = 1.0
    var collapseResponse = 0.35
    var collapseDamping = 1.0
    var hoverToExpand = true
    var hoverDelay = 0.1
    var alertDuration = 3.0
    var haptics = true
    var showSecondary = true
    var followActiveScreen = true
    var nowPlaying = true
    var pillWidth: CGFloat = 120
    var pillHeight: CGFloat = 32
    var pillTopInset: CGFloat = 6

    static func load(from url: URL) throws -> Config {
        guard let overrides = try? Data(contentsOf: url) else { return Config() }
        return try decode(overrides)
    }

    static func decode(_ overrides: Data) throws -> Config {
        let defaults = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Config())) as? [String: Any] ?? [:]
        guard let user = try JSONSerialization.jsonObject(with: overrides) as? [String: Any] else {
            throw ConfigError.notAnObject
        }
        let merged = defaults.merging(user) { _, override in override }
        return try JSONDecoder().decode(Config.self, from: JSONSerialization.data(withJSONObject: merged))
    }
}

enum ConfigError: Error {
    case notAnObject
}

enum Paths {
    static let directory = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/island")
    static let socket = directory.appending(path: "island.sock")
    static let config = directory.appending(path: "config.json")
}
