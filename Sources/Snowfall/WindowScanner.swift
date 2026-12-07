import AppKit
import ApplicationServices

/// A normal on-screen window, in global display coordinates (origin top-left of the primary display, y down).
struct WinInfo {
    let id: Int
    let rect: CGRect
}

struct ScanResult {
    var windows: [WinInfo] = []     // front to back
    var dockWindows: [CGRect] = []  // windows owned by the Dock process
}

/// Reads window geometry through CoreGraphics. Bounds and owner names are available without
/// any special permission (only window *titles* need Screen Recording, and we never read them).
enum WindowScanner {

    static func scan() -> ScanResult {
        var result = ScanResult()
        let myPID = Int(ProcessInfo.processInfo.processIdentifier)
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return result
        }

        for d in list {
            guard let layer = (d[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  let rect = bounds(of: d) else { continue }
            let owner = (d[kCGWindowOwnerName as String] as? String) ?? ""

            if owner == "Dock" {
                if layer > 0 && rect.width > 1 && rect.height > 1 {
                    result.dockWindows.append(rect)
                }
                continue
            }
            if owner == "Window Server" { continue }

            // Regular app windows live on layer 0.
            guard layer == 0 else { continue }
            let pid = (d[kCGWindowOwnerPID as String] as? NSNumber)?.intValue ?? -1
            if pid == myPID { continue }
            let alpha = (d[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            if alpha < 0.5 { continue }
            if rect.width < 120 || rect.height < 60 { continue }
            guard let id = (d[kCGWindowNumber as String] as? NSNumber)?.intValue else { continue }

            result.windows.append(WinInfo(id: id, rect: rect))
        }
        return result
    }

    /// IDs of every window that still exists (on-screen, minimized or on another Space).
    /// A window that is gone from this set has been closed.
    static func allWindowIDs() -> Set<Int> {
        let options: CGWindowListOption = [.optionAll]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var ids = Set<Int>()
        for d in list {
            if let n = (d[kCGWindowNumber as String] as? NSNumber)?.intValue {
                ids.insert(n)
            }
        }
        return ids
    }

    private static func bounds(of d: [String: Any]) -> CGRect? {
        guard let b = d[kCGWindowBounds as String] as? [String: Any],
              let x = (b["X"] as? NSNumber)?.doubleValue,
              let y = (b["Y"] as? NSNumber)?.doubleValue,
              let w = (b["Width"] as? NSNumber)?.doubleValue,
              let h = (b["Height"] as? NSNumber)?.doubleValue else { return nil }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    // MARK: - Dock

    /// Frame of the Dock's icon strip via the Accessibility API. Only works once the user has
    /// granted Accessibility access; returns nil otherwise. Coordinates are global (top-left origin).
    static func axDockFrame() -> CGRect? {
        guard AXIsProcessTrusted() else { return nil }
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }
        let element = AXUIElementCreateApplication(dock.processIdentifier)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else { return nil }

        for child in children {
            var roleRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXRoleAttribute as CFString, &roleRef)
            guard (roleRef as? String) == "AXList" else { continue }

            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef)
            AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef)

            var point = CGPoint.zero
            var size = CGSize.zero
            if let p = posRef, CFGetTypeID(p) == AXValueGetTypeID(),
               let s = sizeRef, CFGetTypeID(s) == AXValueGetTypeID(),
               AXValueGetValue(p as! AXValue, .cgPoint, &point),
               AXValueGetValue(s as! AXValue, .cgSize, &size),
               size.width > 1, size.height > 1 {
                return CGRect(origin: point, size: size)
            }
        }
        return nil
    }

    private enum Side {
        case bottom, left, right
    }

    /// Best estimate of the Dock's rectangle on `screen`, in global display coordinates, or nil when
    /// the Dock isn't visible there (auto-hide, or it lives on another display).
    static func dockRect(screen: NSScreen, cg: CGRect, scan: ScanResult, axFrame: CGRect?) -> CGRect? {
        let f = screen.frame
        let v = screen.visibleFrame
        let bottom = v.minY - f.minY
        let left = v.minX - f.minX
        let right = f.maxX - v.maxX
        let minThickness: CGFloat = 24

        var found: Side?
        var thick: CGFloat = 0
        if bottom > minThickness {
            found = .bottom
            thick = bottom
        } else if left > minThickness {
            found = .left
            thick = left
        } else if right > minThickness {
            found = .right
            thick = right
        }
        guard let side = found else { return nil }

        // 1) Accessibility: the most precise horizontal/vertical extent.
        if let ax = axFrame, ax.intersects(cg) {
            switch side {
            case .bottom:
                return CGRect(x: ax.minX, y: cg.maxY - thick + 3, width: ax.width, height: thick)
            case .left:
                return CGRect(x: cg.minX, y: ax.minY - 6, width: thick, height: ax.height + 12)
            case .right:
                return CGRect(x: cg.maxX - thick, y: ax.minY - 6, width: thick, height: ax.height + 12)
            }
        }

        // 2) A Dock-owned window that looks like the Dock itself.
        func plausible(_ r: CGRect) -> Bool {
            guard r.intersects(cg) else { return false }
            switch side {
            case .bottom:
                return r.maxY >= cg.maxY - 60 && r.height >= 24 && r.height <= thick + 140
                    && r.width >= 100 && r.width < cg.width - 8
            case .left:
                return r.minX <= cg.minX + 60 && r.width >= 24 && r.width <= thick + 140
                    && r.height >= 100 && r.height < cg.height - 8
            case .right:
                return r.maxX >= cg.maxX - 60 && r.width >= 24 && r.width <= thick + 140
                    && r.height >= 100 && r.height < cg.height - 8
            }
        }
        let candidates = scan.dockWindows.filter(plausible)
        if let best = candidates.min(by: { $0.width * $0.height < $1.width * $1.height }) {
            return best
        }

        // 3) Fallback: estimate the icon strip from the Dock preferences and centre it.
        let dd = UserDefaults(suiteName: "com.apple.dock")
        let apps = dd?.array(forKey: "persistent-apps")?.count ?? 8
        let others = dd?.array(forKey: "persistent-others")?.count ?? 1
        let showRecents = (dd?.object(forKey: "show-recents") as? Bool) ?? true
        let recents = showRecents ? min(dd?.array(forKey: "recent-apps")?.count ?? 0, 3) : 0
        var tile = CGFloat(dd?.double(forKey: "tilesize") ?? 0)
        if tile < 16 { tile = 64 }
        let slots = CGFloat(apps + others + recents + 2) + 1.0   // + Finder, Trash, separators
        let slot = tile * 1.05 + 2

        switch side {
        case .bottom:
            let length = min(slots * slot, cg.width - 80)
            return CGRect(x: cg.midX - length / 2, y: cg.maxY - thick + 3, width: length, height: thick)
        case .left:
            let length = min(slots * slot, cg.height - 120)
            return CGRect(x: cg.minX, y: cg.midY - length / 2, width: thick, height: length)
        case .right:
            let length = min(slots * slot, cg.height - 120)
            return CGRect(x: cg.maxX - thick, y: cg.midY - length / 2, width: thick, height: length)
        }
    }
}
