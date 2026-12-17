import AppKit

@MainActor
final class IslandController {
    private static let leaveGrace = 0.3

    private var store = ActivityStore()
    private var config: Config
    private var layout: Layout
    private let view = IslandView()
    private let panel = IslandController.makePanel()
    private var server: SocketServer?
    private var expiries: [String: DispatchWorkItem] = [:]
    private var owners: [String: any DispatchSourceProcess] = [:]
    private var nowPlaying: NowPlaying?
    private var placedScreen: CGRect?
    private var pendingHover: DispatchWorkItem?
    private var alertEnd: DispatchWorkItem?
    private var isHovering = false
    private var isYielding = false
    private var isAlerting = false
    private var isPinned = false
    private var shown = Presentation.idle

    init() {
        config = (try? Config.load(from: Paths.config)) ?? Config()
        layout = Layout(notch: Notch(width: 0, height: 0, isHardware: false), config: config)
        panel.contentView = view
        view.onHover = { [weak self] zone in self?.hoverChanged(zone) }
        view.onClick = { [weak self] id in self?.clicked(id) }
        view.onControl = { [weak self] control in self?.nowPlaying?.send(control) }
        view.onAppearance = { [weak self] in self?.render() }
        nowPlaying = NowPlaying { [weak self] activity in self?.nowPlayingChanged(activity) }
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
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.followActiveScreen() }
        }
        applyProviders()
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
        if let pid = change.pid {
            watchOwner(of: change.id, pid: pid)
        }
        if change.ttl != nil {
            expiries.removeValue(forKey: change.id)?.cancel()
        }
        if let ttl = change.ttl, ttl > 0 {
            expiries[change.id] = schedule(after: ttl) { [weak self] in
                self?.dismiss(change.id)
                self?.render()
            }
        }
        guard change.alert == true, store.activities.contains(where: { $0.id == change.id }) else { return }
        store.promote(change.id)
        isAlerting = true
        alertEnd?.cancel()
        alertEnd = schedule(after: config.alertDuration) { [weak self] in
            self?.isAlerting = false
            self?.render()
        }
    }

    private func watchOwner(of id: String, pid: Int32) {
        guard owners[id]?.handle != pid else { return }
        owners.removeValue(forKey: id)?.cancel()
        guard kill(pid, 0) == 0 else {
            dismiss(id)
            return
        }
        let exit = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        exit.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.dismiss(id)
                self?.render()
            }
        }
        exit.resume()
        owners[id] = exit
    }

    private func dismiss(_ id: String) {
        store.remove(id)
        expiries.removeValue(forKey: id)?.cancel()
        owners.removeValue(forKey: id)?.cancel()
    }

    private func clear() {
        for id in store.activities.map(\.id) {
            dismiss(id)
        }
        isPinned = false
    }

    private func nowPlayingChanged(_ activity: Activity?) {
        guard let activity else {
            dismiss(NowPlaying.id)
            render()
            return
        }
        show(activity)
        render()
    }

    private func applyProviders() {
        guard config.nowPlaying else {
            nowPlaying?.stop()
            dismiss(NowPlaying.id)
            return
        }
        nowPlaying?.start()
    }

    private func reload() -> Reply {
        do {
            config = try Config.load(from: Paths.config)
        } catch {
            return .failure("config.json: \(Self.describe(error))")
        }
        applyProviders()
        placeAndRender()
        return Reply()
    }

    private var presentation: Presentation {
        guard store.primary != nil, !isYielding else { return .idle }
        return isHovering || isAlerting || isPinned ? .expanded : .compact
    }

    private func render() {
        let next = presentation
        if next == .expanded, shown != .expanded, isHovering, config.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        let motion = isYielding ? Motion.yield : Motion.between(shown, next, config: config)
        shown = next
        view.render(
            IslandState(
                presentation: next,
                activities: store.activities,
                controlsFor: NowPlaying.id,
                showsCount: config.showSecondary
            ),
            layout: layout,
            motion: motion
        )
    }

    private func followActiveScreen() {
        guard config.followActiveScreen, preferredScreen()?.frame != placedScreen else { return }
        placeAndRender()
    }

    private func placeAndRender() {
        guard let screen = preferredScreen() else { return }
        placedScreen = screen.frame
        layout = Layout(notch: Notch(screen: screen, config: config), config: config)
        let size = layout.windowSize
        panel.setFrame(
            NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height),
            display: false
        )
        render()
    }

    /// Over the island it expands after `hoverDelay`. In the menu bar beside it, it yields at
    /// once so the menus it covers can be reached. Leaving it otherwise keeps it open for
    /// `leaveGrace`, so a pointer that overshoots an edge does not collapse it.
    private func hoverChanged(_ zone: HoverZone?) {
        pendingHover?.cancel()
        isYielding = zone == .menuBar
        switch zone {
        case .island where config.hoverToExpand && store.primary != nil && !isHovering:
            pendingHover = schedule(after: config.hoverDelay) { [weak self] in
                self?.isHovering = true
                self?.render()
            }
        case .island:
            break
        case .menuBar:
            isHovering = false
        case nil where isHovering:
            pendingHover = schedule(after: Self.leaveGrace) { [weak self] in
                self?.isHovering = false
                self?.render()
            }
        case nil:
            break
        }
        render()
    }

    private func clicked(_ id: String?) {
        let activity = id.flatMap { id in store.activities.first { $0.id == id } } ?? store.primary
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

    private func preferredScreen() -> NSScreen? {
        let screens = NSScreen.screens
        if config.followActiveScreen,
           let window = Self.frontmostWindowFrame(primaryHeight: screens.first?.frame.height ?? 0),
           let index = Layout.screenIndex(holding: window, in: screens.map(\.frame)) {
            return screens[index]
        }
        return screens.first { $0.auxiliaryTopLeftArea != nil } ?? NSScreen.main ?? screens.first
    }

    private static func frontmostWindowFrame(primaryHeight: CGFloat) -> CGRect? {
        guard let owner = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }
        let front = windows.first {
            $0[kCGWindowOwnerPID as String] as? pid_t == owner && $0[kCGWindowLayer as String] as? Int == 0
        }
        guard let bounds = front?[kCGWindowBounds as String] as? NSDictionary,
              let topLeft = CGRect(dictionaryRepresentation: bounds)
        else { return nil }
        return CGRect(x: topLeft.minX, y: primaryHeight - topLeft.maxY, width: topLeft.width, height: topLeft.height)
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
