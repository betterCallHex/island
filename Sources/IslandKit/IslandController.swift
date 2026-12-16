import AppKit

@MainActor
final class IslandController {
    private var store = ActivityStore()
    private var config: Config
    private var layout: Layout
    private let view = IslandView()
    private let panel = IslandController.makePanel()
    private var server: SocketServer?
    private var expiries: [String: DispatchWorkItem] = [:]
    private var pendingHover: DispatchWorkItem?
    private var alertEnd: DispatchWorkItem?
    private var isHovering = false
    private var isAlerting = false
    private var isPinned = false
    private var shown = Presentation.idle

    init() {
        config = (try? Config.load(from: Paths.config)) ?? Config()
        layout = Layout(notch: Notch(width: 0, height: 0, isHardware: false), config: config)
        panel.contentView = view
        view.onHover = { [weak self] inside in self?.hoverChanged(inside) }
        view.onClick = { [weak self] target in self?.clicked(target) }
    }

    func start() throws {
        try FileManager.default.createDirectory(at: Paths.directory, withIntermediateDirectories: true)
        let server = SocketServer(path: Paths.socket.path) { [weak self] line in
            self?.respond(to: line) ?? Data()
        }
        try server.start()
        self.server = server
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.placeAndRender() }
        }
        placeAndRender()
        panel.orderFrontRegardless()
    }

    func respond(to line: Data) -> Data {
        (try? JSONEncoder().encode(handle(line))) ?? Data()
    }

    private func handle(_ line: Data) -> Reply {
        let command: Command
        do {
            command = try JSONDecoder().decode(Command.self, from: line)
        } catch {
            return .failure(Self.describe(error))
        }
        switch command.operation {
        case .show:
            guard let activity = command.activity else { return .failure("show needs an id") }
            show(activity)
        case .dismiss:
            guard let id = command.id else { return .failure("dismiss needs an id") }
            dismiss(id)
        case .clear:
            clear()
        case .list:
            return Reply(activities: store.activities)
        case .expand:
            isPinned = true
        case .collapse:
            isPinned = false
        case .reload:
            return reload()
        }
        render()
        return Reply()
    }

    private func show(_ change: Activity) {
        store.upsert(change)
        if change.ttl != nil {
            expiries.removeValue(forKey: change.id)?.cancel()
        }
        if let ttl = change.ttl, ttl > 0 {
            expiries[change.id] = schedule(after: ttl) { [weak self] in
                self?.dismiss(change.id)
                self?.render()
            }
        }
        guard change.alert == true else { return }
        isAlerting = true
        alertEnd?.cancel()
        alertEnd = schedule(after: config.alertDuration) { [weak self] in
            self?.isAlerting = false
            self?.render()
        }
    }

    private func dismiss(_ id: String) {
        store.remove(id)
        expiries.removeValue(forKey: id)?.cancel()
    }

    private func clear() {
        store.removeAll()
        expiries.values.forEach { $0.cancel() }
        expiries.removeAll()
        isPinned = false
    }

    private func reload() -> Reply {
        do {
            config = try Config.load(from: Paths.config)
        } catch {
            return .failure("config.json: \(Self.describe(error))")
        }
        placeAndRender()
        return Reply()
    }

    private var presentation: Presentation {
        guard store.primary != nil else { return .idle }
        return isHovering || isAlerting || isPinned ? .expanded : .compact
    }

    private func render() {
        let next = presentation
        if next == .expanded, shown != .expanded, isHovering, config.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        let motion = Motion.between(shown, next, config: config)
        shown = next
        view.render(
            IslandState(presentation: next, primary: store.primary, secondary: store.secondary),
            layout: layout,
            motion: motion
        )
    }

    private func placeAndRender() {
        guard let screen = Self.preferredScreen() else { return }
        layout = Layout(notch: Notch(screen: screen, config: config), config: config)
        let size = layout.windowSize
        panel.setFrame(
            NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height),
            display: false
        )
        render()
    }

    private func hoverChanged(_ inside: Bool) {
        pendingHover?.cancel()
        guard inside else {
            isHovering = false
            render()
            return
        }
        guard config.hoverToExpand, store.primary != nil else { return }
        pendingHover = schedule(after: config.hoverDelay) { [weak self] in
            self?.isHovering = true
            self?.render()
        }
    }

    private func clicked(_ target: IslandView.Target) {
        let activity = target == .bubble ? store.secondary : store.primary
        guard let destination = activity?.open?.nonEmpty else {
            isPinned.toggle()
            render()
            return
        }
        let url = Artwork.isFile(destination)
            ? URL(fileURLWithPath: (destination as NSString).expandingTildeInPath)
            : URL(string: destination)
        if let url { NSWorkspace.shared.open(url) }
    }

    private func schedule(after delay: Double, _ action: @escaping @MainActor @Sendable () -> Void) -> DispatchWorkItem {
        let work = DispatchWorkItem { MainActor.assumeIsolated(action) }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        return work
    }

    private static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.auxiliaryTopLeftArea != nil } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case DecodingError.keyNotFound(let key, _):
            "missing \(key.stringValue)"
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context):
            "wrong type for \(context.codingPath.map(\.stringValue).joined(separator: "."))"
        case DecodingError.dataCorrupted(let context) where context.codingPath.last?.stringValue == "op":
            "unknown op; see `island help`"
        case is DecodingError:
            "invalid JSON"
        default:
            "\(error)"
        }
    }
}

@MainActor
public enum IslandApplication {
    public static func run() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let controller = IslandController()
        do {
            try controller.start()
        } catch UnixSocket.Failure.alreadyRunning {
            FileHandle.standardError.write(Data("island is already running\n".utf8))
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("island failed to start: \(error)\n".utf8))
            exit(1)
        }
        withExtendedLifetime(controller) { application.run() }
    }
}
