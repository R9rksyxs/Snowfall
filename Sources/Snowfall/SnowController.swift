import AppKit
import SpriteKit

/// A transparent, click-through window covering one display, hosting the SpriteKit snow scene.
final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { return false }
    override var canBecomeMain: Bool { return false }
}

final class Overlay {
    let screen: NSScreen
    let cgFrame: CGRect          // display frame in global CG coordinates (top-left origin)
    let window: OverlayWindow
    let view: SKView
    let scene: SnowScene
    private(set) var shown = false

    init(screen: NSScreen, primaryHeight: CGFloat) {
        let f = screen.frame
        self.screen = screen
        self.cgFrame = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)

        let w = OverlayWindow(contentRect: f, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.level = .screenSaver
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.animationBehavior = .none
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        w.setFrame(f, display: false)

        let v = SKView(frame: NSRect(origin: .zero, size: f.size))
        v.allowsTransparency = true
        v.ignoresSiblingOrder = true
        v.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60

        let s = SnowScene(size: f.size)
        s.scaleMode = .resizeFill
        s.backgroundColor = .clear
        v.presentScene(s)
        w.contentView = v

        self.window = w
        self.view = v
        self.scene = s
    }

    func setVisible(_ on: Bool) {
        if on == shown { return }
        shown = on
        if on {
            view.isPaused = false
            window.orderFrontRegardless()
        } else {
            window.orderOut(nil)
            view.isPaused = true
        }
    }

    func updateFrameRate() {
        view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
    }

    func close() {
        window.orderOut(nil)
        view.presentScene(nil)
    }
}

/// Owns one overlay per display and feeds each scene with the current window layout.
final class SnowController {
    private var overlays: [Overlay] = []
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    private var prevRects: [Int: CGRect] = [:]
    private var movingUntil: TimeInterval = 0
    private var knownIDs: Set<Int> = []
    private var lastKnown: TimeInterval = 0
    private var axFrame: CGRect?
    private var lastAX: TimeInterval = -10

    func start() {
        buildOverlays()

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                        object: nil, queue: .main) { [weak self] _ in
            self?.buildOverlays()
        })
        observers.append(nc.addObserver(forName: SnowSettings.didChange,
                                        object: nil, queue: .main) { [weak self] _ in
            self?.settingsChanged()
        })
        observers.append(nc.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange,
                                        object: nil, queue: .main) { [weak self] _ in
            self?.overlays.forEach { $0.updateFrameRate() }
        })

        scheduleTick(after: 0.05)
    }

    func clearSnow() {
        overlays.forEach { $0.scene.requestClear() }
    }

    // MARK: Overlays

    private func buildOverlays() {
        overlays.forEach { $0.close() }
        overlays.removeAll()

        let screens = NSScreen.screens
        guard let primary = screens.first else { return }
        let config = SnowSettings.shared.currentConfig()
        for s in screens {
            let overlay = Overlay(screen: s, primaryHeight: primary.frame.height)
            overlay.scene.submit(config: config)
            overlays.append(overlay)
        }
        prevRects.removeAll()
        scheduleTick(after: 0.05)
    }

    private func settingsChanged() {
        let config = SnowSettings.shared.currentConfig()
        overlays.forEach { $0.scene.submit(config: config) }
        scheduleTick(after: 0.01)
    }

    // MARK: Scanning loop

    private func scheduleTick(after interval: TimeInterval) {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private static func differs(_ a: CGRect, _ b: CGRect) -> Bool {
        return abs(a.minX - b.minX) > 0.5 || abs(a.minY - b.minY) > 0.5
            || abs(a.width - b.width) > 0.5 || abs(a.height - b.height) > 0.5
    }

    private func tick() {
        let settings = SnowSettings.shared
        guard settings.enabled else {
            overlays.forEach { $0.setVisible(false) }
            scheduleTick(after: 0.5)
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let scan = WindowScanner.scan()

        // Detect movement (to scan faster while a window is being dragged) and closed windows.
        var current: [Int: CGRect] = [:]
        var moved = false
        for w in scan.windows {
            current[w.id] = w.rect
            if let p = prevRects[w.id], SnowController.differs(p, w.rect) {
                moved = true
            }
        }
        var vanished = false
        for id in prevRects.keys where current[id] == nil {
            vanished = true
            break
        }
        prevRects = current
        if moved { movingUntil = now + 0.8 }

        if vanished || now - lastKnown > 1.0 {
            knownIDs = WindowScanner.allWindowIDs()
            lastKnown = now
        }
        if now - lastAX > 1.0 {
            axFrame = WindowScanner.axDockFrame()
            lastAX = now
        }

        for overlay in overlays {
            let cg = overlay.cgFrame
            var wins: [LedgeSource] = []
            var fullscreen = false
            var isFront = true

            for w in scan.windows {
                let inter = w.rect.intersection(cg)
                if inter.isNull || inter.isEmpty { continue }
                if inter.width * inter.height < 0.5 * w.rect.width * w.rect.height { continue }
                if isFront {
                    if w.rect.width >= cg.width - 2 && w.rect.height >= cg.height - 2 {
                        fullscreen = true
                    }
                    isFront = false
                }
                wins.append(LedgeSource(id: w.id, rect: w.rect.offsetBy(dx: -cg.minX, dy: -cg.minY)))
            }

            var dockLocal: CGRect?
            if let dr = WindowScanner.dockRect(screen: overlay.screen, cg: cg, scan: scan, axFrame: axFrame) {
                dockLocal = dr.offsetBy(dx: -cg.minX, dy: -cg.minY)
            }

            overlay.scene.submit(snapshot: ScreenSnapshot(windows: wins, dock: dockLocal, knownIDs: knownIDs))
            overlay.setVisible(!(fullscreen && settings.pauseInFullscreen))
        }

        scheduleTick(after: now < movingUntil ? 1.0 / 30.0 : 0.2)
    }
}
