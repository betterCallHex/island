import Foundation

struct Activity: Codable, Equatable, Sendable {
    var id: String
    var icon: String?
    var tint: String?
    var title: String?
    var subtitle: String?
    var trailing: String?
    var progress: Double?
    var busy: Bool?
    var wave: Bool?
    var elapsed: Double?
    var duration: Double?
    var priority: Int?
    var ttl: Double?
    var alert: Bool?
    var open: String?
    var pid: Int32?
    /// When `elapsed` was true, in seconds of system uptime. Stamped on arrival, never sent.
    var elapsedAt: Double?

    private enum CodingKeys: String, CodingKey {
        case id, icon, tint, title, subtitle, trailing, progress, busy, wave, elapsed, duration
        case priority, ttl, alert, open, pid
    }

    /// Seconds into the item at `now`: `elapsed` runs on while `wave` is true, up to `duration`.
    func position(at now: Double) -> Double? {
        guard let elapsed else { return nil }
        let running = wave == true ? max(0, now - (elapsedAt ?? now)) : 0
        return min(max(elapsed + running, 0), duration ?? .infinity)
    }

    func merged(with change: Activity) -> Activity {
        Activity(
            id: id,
            icon: change.icon ?? icon,
            tint: change.tint ?? tint,
            title: change.title ?? title,
            subtitle: change.subtitle ?? subtitle,
            trailing: change.trailing ?? trailing,
            progress: change.progress ?? progress,
            busy: change.busy ?? busy,
            wave: change.wave ?? wave,
            elapsed: change.elapsed ?? elapsed,
            duration: change.duration ?? duration,
            priority: change.priority ?? priority,
            ttl: change.ttl ?? ttl,
            alert: change.alert ?? alert,
            open: change.open ?? open,
            pid: change.pid ?? pid,
            elapsedAt: change.elapsed != nil ? change.elapsedAt : elapsedAt
        )
    }
}

enum Operation: String, Decodable {
    case show, dismiss, clear, list, expand, collapse, reload
}

struct Command: Decodable {
    var operation: Operation
    var id: String?
    var activity: Activity?

    private enum CodingKeys: String, CodingKey {
        case operation = "op"
        case id
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        operation = try container.decode(Operation.self, forKey: .operation)
        id = try container.decodeIfPresent(String.self, forKey: .id)
        activity = operation == .show ? try Activity(from: decoder) : nil
    }
}

struct Reply: Encodable {
    var ok = true
    var error: String?
    var activities: [Activity]?

    static func failure(_ message: String) -> Reply {
        Reply(ok: false, error: message)
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
