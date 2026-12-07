import SpriteKit
import AppKit

// MARK: - Value types

struct EdgeSpan {
    var a: CGFloat
    var b: CGFloat
}

struct LedgeSource {
    let id: Int
    let rect: CGRect   // screen-local, top-left origin, y down
}

struct ScreenSnapshot {
    var windows: [LedgeSource]   // front to back
    var dock: CGRect?
    var knownIDs: Set<Int>
}

struct SnowConfig: Equatable {
    var density: CGFloat
    var depth: CGFloat
    var onWindows: Bool
    var onDock: Bool
}

private func rand(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
    return CGFloat.random(in: a...b)
}

// MARK: - Particles

/// A falling snowflake. "Far" flakes are small, slow and land on ledges; "near" flakes are larger,
/// faster and blurrier and simply drift in front of everything (they never collide).
final class Flake {
    var x: CGFloat = 0
    var y: CGFloat = 0          // top-left origin, y down
    var vy: CGFloat = 40
    var size: CGFloat = 3
    var phase: CGFloat = 0
    var freq: CGFloat = 1
    var sway: CGFloat = 8
    var drift: CGFloat = 1
    var near = false
    let node: SKSpriteNode

    init(texture: SKTexture) {
        node = SKSpriteNode(texture: texture)
    }
}

/// Snow that tumbles off a window that was dragged away or closed.
final class Debris {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var vx: CGFloat = 0
    var vy: CGFloat = 0
    var life: CGFloat = 1
    var maxLife: CGFloat = 1
    var baseAlpha: CGFloat = 0.9
    let node: SKSpriteNode

    init(texture: SKTexture) {
        node = SKSpriteNode(texture: texture)
    }
}

// MARK: - Ledge (a window top edge or the Dock top, with a snow height-map)

final class Ledge {
    static let colW: CGFloat = 3

    let id: Int
    let isDock: Bool
    var x0: CGFloat
    var y: CGFloat
    var width: CGFloat
    var maxDepth: CGFloat
    var heights: [CGFloat]
    var visible: [EdgeSpan] = []
    var needsRedraw = true
    var isInitialized = false
    var lastDraw: CGFloat = 0
    var lastSeen: CGFloat = 0
    let seed: CGFloat
    let node = SKShapeNode()

    init(id: Int, x0: CGFloat, y: CGFloat, width: CGFloat, maxDepth: CGFloat, isDock: Bool) {
        self.id = id
        self.isDock = isDock
        self.x0 = x0
        self.y = y
        self.width = width
        self.maxDepth = maxDepth
        self.heights = [CGFloat](repeating: 0, count: max(1, Int(ceil(width / Ledge.colW))))
        self.seed = CGFloat(abs(id) % 97) * 0.7

        node.fillColor = SKColor(white: 1.0, alpha: 0.97)
        node.strokeColor = SKColor(red: 0.60, green: 0.71, blue: 0.87, alpha: 0.70)
        node.lineWidth = 0.8
        node.lineJoin = .round
        node.isAntialiased = true
        node.zPosition = 1
    }

    func update(x0 newX0: CGFloat, y newY: CGFloat, width newWidth: CGFloat, maxDepth newDepth: CGFloat) {
        let count = max(1, Int(ceil(newWidth / Ledge.colW)))
        if count > heights.count {
            heights.append(contentsOf: [CGFloat](repeating: 0, count: count - heights.count))
            needsRedraw = true
        } else if count < heights.count {
            heights.removeLast(heights.count - count)
            needsRedraw = true
        }
        if abs(newWidth - width) > 0.01 || abs(newDepth - maxDepth) > 0.01 {
            needsRedraw = true
        }
        x0 = newX0
        y = newY
        width = newWidth
        maxDepth = newDepth
    }

    func setVisible(_ spans: [EdgeSpan]) {
        var changed = spans.count != visible.count
        if !changed {
            for i in 0..<spans.count {
                if abs(spans[i].a - visible[i].a) > 0.5 || abs(spans[i].b - visible[i].b) > 0.5 {
                    changed = true
                    break
                }
            }
        }
        if changed {
            visible = spans
            needsRedraw = true
        }
    }

    func isVisible(at x: CGFloat) -> Bool {
        for s in visible where x >= s.a && x <= s.b {
            return true
        }
        return false
    }

    /// Snow height (points) above the ledge line at absolute x.
    func height(at x: CGFloat) -> CGFloat {
        let f = (x - x0) / Ledge.colW - 0.5
        let i = Int(f.rounded(.down))
        let t = f - CGFloat(i)
        let h0 = (i >= 0 && i < heights.count) ? heights[i] : 0
        let h1 = (i + 1 >= 0 && i + 1 < heights.count) ? heights[i + 1] : 0
        return h0 + (h1 - h0) * t
    }

    /// Maximum height of column `i`: a soft mound that tapers towards both ends, with gentle lumps.
    func cap(_ i: Int) -> CGFloat {
        let x = (CGFloat(i) + 0.5) * Ledge.colW
        let d = min(x, width - x)
        let taper = min(28, width * 0.5)
        var t = taper > 0 ? d / taper : 0
        t = min(max(t, 0), 1)
        let smooth = t * t * (3 - 2 * t)
        let lump = 1 + 0.10 * sin(CGFloat(i) * 0.19 + seed) + 0.06 * sin(CGFloat(i) * 0.53 + seed * 1.7)
        return maxDepth * smooth * lump
    }

    func add(at x: CGFloat, area: CGFloat) {
        let n = heights.count
        guard n > 0 else { return }
        let raw = Int(((x - x0) / Ledge.colW).rounded(.down))
        let i = min(max(raw, 0), n - 1)
        let amount = area / Ledge.colW
        deposit(i, amount * 0.5)
        deposit(i - 1, amount * 0.25)
        deposit(i + 1, amount * 0.25)
    }

    private func deposit(_ i: Int, _ amount: CGFloat) {
        guard i >= 0 && i < heights.count else { return }
        let old = heights[i]
        let new = min(old + amount, cap(i))
        if new - old > 0.001 {
            heights[i] = new
            needsRedraw = true
        }
    }

    func scale(by k: CGFloat) {
        for i in 0..<heights.count {
            heights[i] *= k
        }
        needsRedraw = true
    }

    /// One diffusion step so the mound stays smooth, then clamp to the cap.
    func relax() {
        let n = heights.count
        guard n > 2 else { return }
        var out = heights
        for i in 0..<n {
            let l = i > 0 ? heights[i - 1] : 0
            let r = i < n - 1 ? heights[i + 1] : 0
            var v = heights[i] + 0.22 * (l + r - 2 * heights[i])
            v = min(v, cap(i))
            out[i] = max(v, 0)
        }
        heights = out
    }

    func redraw() {
        var maxH: CGFloat = 0
        for h in heights where h > maxH {
            maxH = h
        }
        if maxH < 0.4 || visible.isEmpty {
            node.path = nil
            return
        }
        let path = CGMutablePath()
        let base: CGFloat = -1.5
        for s in visible {
            let a = max(s.a, x0) - x0
            let b = min(s.b, x0 + width) - x0
            if b - a < 2 { continue }
            path.move(to: CGPoint(x: a, y: base))
            path.addLine(to: CGPoint(x: a, y: height(at: x0 + a)))
            var x = a + 2
            while x < b {
                path.addLine(to: CGPoint(x: x, y: height(at: x0 + x)))
                x += 2
            }
            path.addLine(to: CGPoint(x: b, y: height(at: x0 + b)))
            path.addLine(to: CGPoint(x: b, y: base))
            path.closeSubpath()
        }
        node.path = path
    }
}

// MARK: - Flake artwork

enum FlakeArt {
    /// A small soft disc with a faint cool halo so it stays visible on white windows too.
    static func makeTexture(soft: Bool) -> SKTexture {
        let side = 64
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return SKTexture()
        }
        let c = CGPoint(x: CGFloat(side) / 2, y: CGFloat(side) / 2)

        func radial(_ colors: [CGColor], _ locations: [CGFloat], _ radius: CGFloat) {
            guard let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations) else { return }
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: radius, options: [])
        }

        let halo = CGColor(srgbRed: 0.42, green: 0.55, blue: 0.80, alpha: soft ? 0.10 : 0.34)
        let haloClear = CGColor(srgbRed: 0.42, green: 0.55, blue: 0.80, alpha: 0)
        radial([halo, haloClear], [0, 1], 31)

        let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let whiteSoft = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95)
        let whiteClear = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)
        if soft {
            radial([whiteSoft, whiteClear], [0, 1], 28)
        } else {
            radial([white, white, whiteClear], [0, 0.55, 1], 19)
        }

        guard let image = ctx.makeImage() else { return SKTexture() }
        let texture = SKTexture(cgImage: image)
        texture.filteringMode = .linear
        return texture
    }
}

// MARK: - Scene

final class SnowScene: SKScene {
    static let dockID = -1
    /// How much landed snow area turns into mound height. Tuned so a window fills in about two minutes.
    static let accumulation: CGFloat = 1.5
    static let crisp = FlakeArt.makeTexture(soft: false)
    static let soft = FlakeArt.makeTexture(soft: true)

    // Cross-thread mailbox: the controller writes, update() reads.
    private let lock = NSLock()
    private var pendingSnapshot: ScreenSnapshot?
    private var pendingConfig: SnowConfig?
    private var pendingClear = false

    private var config = SnowConfig(density: 1, depth: 7, onWindows: true, onDock: true)
    private var flakes: [Flake] = []
    private var debris: [Debris] = []
    private var ledges: [Int: Ledge] = [:]
    private var activeLedges: [Ledge] = []
    private var lastTime: TimeInterval = 0
    private var clock: CGFloat = 0
    private var lastSize: CGSize = .zero

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = .clear
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Thread-safe API

    func submit(snapshot: ScreenSnapshot) {
        lock.lock()
        pendingSnapshot = snapshot
        lock.unlock()
    }

    func submit(config: SnowConfig) {
        lock.lock()
        pendingConfig = config
        lock.unlock()
    }

    func requestClear() {
        lock.lock()
        pendingClear = true
        lock.unlock()
    }

    // MARK: Frame loop

    override func update(_ currentTime: TimeInterval) {
        var dt = lastTime == 0 ? 1.0 / 60.0 : currentTime - lastTime
        lastTime = currentTime
        dt = min(max(dt, 0), 0.05)
        let d = CGFloat(dt)
        clock += d

        consumePending()
        if size != lastSize {
            lastSize = size
            syncFlakeCount()
        }

        stepFlakes(d)
        stepDebris(d)
        refreshLedges()
    }

    private func consumePending() {
        lock.lock()
        let snapshot = pendingSnapshot
        let newConfig = pendingConfig
        let clear = pendingClear
        pendingSnapshot = nil
        pendingConfig = nil
        pendingClear = false
        lock.unlock()

        if let c = newConfig {
            config = c
            syncFlakeCount()
        }
        if let s = snapshot {
            apply(s)
        }
        if clear {
            for l in ledges.values {
                shed(l, fraction: 1, burst: true)
            }
        }
    }

    // MARK: Flakes

    private func targetFlakeCount() -> Int {
        let area = size.width * size.height
        let base = 150 * area / (1440 * 900)
        let n = base * config.density
        return Int(min(max(n, 30), 800))
    }

    private func syncFlakeCount() {
        guard size.width > 10 && size.height > 10 else { return }
        let target = targetFlakeCount()
        let firstFill = flakes.isEmpty
        while flakes.count < target {
            flakes.append(makeFlake(initial: firstFill))
        }
        while flakes.count > target {
            let f = flakes.removeLast()
            f.node.removeFromParent()
        }
    }

    private func makeFlake(initial: Bool) -> Flake {
        let near = CGFloat.random(in: 0..<1) < 0.3
        let f = Flake(texture: near ? Self.soft : Self.crisp)
        f.near = near
        if near {
            f.size = rand(4.5, 8.0)
            f.vy = rand(75, 120)
            f.sway = rand(10, 22)
            f.drift = 1.5
            f.node.alpha = rand(0.35, 0.6)
            f.node.zPosition = 3
        } else {
            f.size = rand(2.0, 4.0)
            f.vy = rand(26, 52)
            f.sway = rand(5, 14)
            f.drift = 1.0
            f.node.alpha = rand(0.7, 0.95)
            f.node.zPosition = 2
        }
        f.phase = rand(0, 6.28)
        f.freq = rand(0.7, 1.7)
        f.node.size = CGSize(width: f.size * 1.7, height: f.size * 1.7)
        respawn(f, initial: initial)
        f.node.position = CGPoint(x: f.x, y: size.height - f.y)
        addChild(f.node)
        return f
    }

    private func respawn(_ f: Flake, initial: Bool) {
        f.x = rand(-30, size.width + 30)
        f.y = initial ? rand(-10, size.height) : -rand(4, 70)
    }

    private func windAt(_ t: CGFloat) -> CGFloat {
        return 11 * sin(t * 0.21) + 6 * sin(t * 0.53 + 1.1)
    }

    private func stepFlakes(_ dt: CGFloat) {
        let w = size.width
        let h = size.height
        let wind = windAt(clock)

        for f in flakes {
            let prevY = f.y
            f.y += f.vy * dt
            f.x += (wind * f.drift + f.sway * cos(clock * f.freq + f.phase)) * dt
            if f.x < -40 {
                f.x += w + 80
            } else if f.x > w + 40 {
                f.x -= w + 80
            }

            if !f.near && tryLand(f, prevY: prevY) {
                respawn(f, initial: false)
                f.node.position = CGPoint(x: f.x, y: h - f.y)
                continue
            }
            if f.y > h + 12 {
                respawn(f, initial: false)
            }
            f.node.position = CGPoint(x: f.x, y: h - f.y)
        }
    }

    private func tryLand(_ f: Flake, prevY: CGFloat) -> Bool {
        for l in activeLedges {
            if f.x < l.x0 || f.x > l.x0 + l.width { continue }
            let surface = l.y - l.height(at: f.x)
            if prevY <= surface && f.y >= surface && l.isVisible(at: f.x) {
                let r = f.size / 2
                l.add(at: f.x, area: CGFloat.pi * r * r * Self.accumulation)
                return true
            }
        }
        return false
    }

    // MARK: Debris (snow falling off a moved or closed window)

    private func spawnDebris(x: CGFloat, y: CGFloat, size s: CGFloat, kick: CGFloat) {
        guard debris.count < 200 else { return }
        let d = Debris(texture: Self.crisp)
        d.x = x
        d.y = y
        d.vx = rand(-1, 1) * (25 + kick)
        d.vy = rand(-40, 10)
        d.maxLife = rand(0.9, 1.6)
        d.life = d.maxLife
        d.baseAlpha = rand(0.7, 0.95)
        d.node.size = CGSize(width: s * 1.7, height: s * 1.7)
        d.node.zPosition = 2.5
        d.node.position = CGPoint(x: x, y: size.height - y)
        addChild(d.node)
        debris.append(d)
    }

    private func stepDebris(_ dt: CGFloat) {
        if debris.isEmpty { return }
        let h = size.height
        var i = debris.count - 1
        while i >= 0 {
            let d = debris[i]
            d.vy += 420 * dt
            d.x += d.vx * dt
            d.y += d.vy * dt
            d.life -= dt
            if d.life <= 0 || d.y > h + 20 {
                d.node.removeFromParent()
                debris.remove(at: i)
            } else {
                d.node.alpha = d.baseAlpha * max(0, d.life / d.maxLife)
                d.node.position = CGPoint(x: d.x, y: h - d.y)
            }
            i -= 1
        }
    }

    private func shed(_ l: Ledge, fraction: CGFloat, burst: Bool) {
        let n = l.heights.count
        guard n > 0 else { return }
        let maxSpawn = burst ? 70 : Int(6 + 14 * fraction)
        let step = max(1, n / maxSpawn)
        var i = Int.random(in: 0..<step)
        while i < n {
            let hgt = l.heights[i]
            if hgt > 0.6 {
                let x = l.x0 + (CGFloat(i) + 0.5) * Ledge.colW
                spawnDebris(x: x, y: l.y - hgt, size: 2 + min(hgt, 8) * 0.35, kick: burst ? 20 : 45)
            }
            i += step
        }
        l.scale(by: max(0, 1 - fraction))
    }

    // MARK: Ledges

    private func apply(_ snap: ScreenSnapshot) {
        let h = size.height
        var seen = Set<Int>()
        var occluders: [CGRect] = []

        if let dock = snap.dock {
            if config.onDock && dock.width >= 60 {
                upsert(id: Self.dockID, rect: dock, isDock: true, occluders: [])
                seen.insert(Self.dockID)
            }
            occluders.append(dock)   // the Dock floats above regular windows
        }

        for src in snap.windows {
            let r = src.rect
            if config.onWindows && r.minY > 6 && r.minY < h - 40 && r.width >= 90 {
                upsert(id: src.id, rect: r, isDock: false, occluders: occluders)
                seen.insert(src.id)
            }
            occluders.append(r)
        }

        for id in Array(ledges.keys) where !seen.contains(id) {
            guard let l = ledges[id] else { continue }
            if id == Self.dockID || !config.onWindows {
                removeLedge(id)
            } else if snap.knownIDs.contains(id) {
                // Minimized, on another Space or momentarily ineligible: keep its snow, hidden.
                l.node.isHidden = true
                if clock - l.lastSeen > 600 {
                    removeLedge(id)
                }
            } else {
                // The window was closed: its snow slides off.
                shed(l, fraction: 1, burst: true)
                removeLedge(id)
            }
        }

        activeLedges = ledges.values.filter { !$0.node.isHidden }
    }

    private func removeLedge(_ id: Int) {
        if let l = ledges[id] {
            l.node.removeFromParent()
            ledges[id] = nil
        }
    }

    private func upsert(id: Int, rect: CGRect, isDock: Bool, occluders: [CGRect]) {
        let inset: CGFloat = isDock ? min(14, rect.width * 0.12) : 10   // keeps snow off rounded corners
        let x0 = rect.minX + inset
        let width = rect.width - inset * 2
        let depth = isDock ? config.depth * 0.9 : config.depth

        let ledge: Ledge
        if let existing = ledges[id] {
            ledge = existing
        } else {
            ledge = Ledge(id: id, x0: x0, y: rect.minY, width: width, maxDepth: depth, isDock: isDock)
            ledges[id] = ledge
            addChild(ledge.node)
        }

        // A window dragged quickly shakes part of its snow off.
        if !isDock && ledge.isInitialized {
            let moved = hypot(x0 - ledge.x0, rect.minY - ledge.y)
            if moved > 14 {
                shed(ledge, fraction: min(0.35, moved / 260), burst: false)
            }
        }
        ledge.isInitialized = true
        ledge.node.isHidden = false
        ledge.update(x0: x0, y: rect.minY, width: width, maxDepth: depth)
        ledge.lastSeen = clock

        // Only the part of the top edge that isn't covered by a window in front can hold snow.
        var spans = [EdgeSpan(a: max(x0, 0), b: min(x0 + width, size.width))]
        for o in occluders {
            if o.minY < rect.minY - 1 && o.maxY > rect.minY {
                spans = SnowScene.subtract(spans, EdgeSpan(a: o.minX, b: o.maxX))
                if spans.isEmpty { break }
            }
        }
        spans = spans.filter { $0.b - $0.a > 1 }
        ledge.setVisible(spans)
    }

    private static func subtract(_ base: [EdgeSpan], _ cut: EdgeSpan) -> [EdgeSpan] {
        var out: [EdgeSpan] = []
        for s in base {
            if cut.b <= s.a || cut.a >= s.b {
                out.append(s)
                continue
            }
            if cut.a > s.a {
                out.append(EdgeSpan(a: s.a, b: cut.a))
            }
            if cut.b < s.b {
                out.append(EdgeSpan(a: cut.b, b: s.b))
            }
        }
        return out
    }

    private func refreshLedges() {
        let h = size.height
        for l in ledges.values {
            if l.node.isHidden { continue }
            if l.needsRedraw && clock - l.lastDraw > 0.07 {
                l.relax()
                l.redraw()
                l.lastDraw = clock
                l.needsRedraw = false
            }
            l.node.position = CGPoint(x: l.x0, y: h - l.y)
        }
    }
}
