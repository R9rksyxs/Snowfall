import AppKit
import ServiceManagement
import ApplicationServices

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let controller = SnowController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Snowfall")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Snowfall"
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        controller.start()
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild(menu)
    }

    private func makeItem(_ title: String, _ action: Selector, checked: Bool = false, tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = checked ? .on : .off
        item.tag = tag
        return item
    }

    private func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        let s = SnowSettings.shared

        let header = NSMenuItem(title: "Snowfall", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        menu.addItem(makeItem("Nieve activada", #selector(toggleEnabled), checked: s.enabled))
        menu.addItem(.separator())

        let intensityMenu = NSMenu()
        for option in Intensity.allCases {
            intensityMenu.addItem(makeItem(option.title, #selector(pickIntensity(_:)),
                                           checked: s.intensity == option, tag: option.rawValue))
        }
        let intensityItem = NSMenuItem(title: "Intensidad", action: nil, keyEquivalent: "")
        intensityItem.submenu = intensityMenu
        menu.addItem(intensityItem)

        let depthMenu = NSMenu()
        for option in Depth.allCases {
            depthMenu.addItem(makeItem(option.title, #selector(pickDepth(_:)),
                                       checked: s.depth == option, tag: option.rawValue))
        }
        let depthItem = NSMenuItem(title: "Grosor de la nieve acumulada", action: nil, keyEquivalent: "")
        depthItem.submenu = depthMenu
        menu.addItem(depthItem)

        menu.addItem(.separator())
        menu.addItem(makeItem("Acumular sobre las ventanas", #selector(toggleWindows), checked: s.onWindows))
        menu.addItem(makeItem("Acumular sobre el Dock", #selector(toggleDock), checked: s.onDock))
        menu.addItem(makeItem("Pausar en pantalla completa", #selector(toggleFullscreen), checked: s.pauseInFullscreen))
        menu.addItem(.separator())
        menu.addItem(makeItem("Quitar la nieve acumulada", #selector(clearSnow)))

        if !AXIsProcessTrusted() {
            menu.addItem(makeItem("Ajustar la nieve al Dock con precisión…", #selector(requestAccessibility)))
        }

        menu.addItem(.separator())
        menu.addItem(makeItem("Abrir al iniciar sesión", #selector(toggleLogin), checked: launchesAtLogin()))
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Salir de Snowfall", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    // MARK: Actions

    @objc private func toggleEnabled() {
        SnowSettings.shared.enabled.toggle()
    }

    @objc private func toggleWindows() {
        SnowSettings.shared.onWindows.toggle()
    }

    @objc private func toggleDock() {
        SnowSettings.shared.onDock.toggle()
    }

    @objc private func toggleFullscreen() {
        SnowSettings.shared.pauseInFullscreen.toggle()
    }

    @objc private func pickIntensity(_ sender: NSMenuItem) {
        SnowSettings.shared.intensity = Intensity(rawValue: sender.tag) ?? .normal
    }

    @objc private func pickDepth(_ sender: NSMenuItem) {
        SnowSettings.shared.depth = Depth(rawValue: sender.tag) ?? .normal
    }

    @objc private func clearSnow() {
        controller.clearSnow()
    }

    @objc private func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    @objc private func toggleLogin() {
        do {
            if launchesAtLogin() {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("Snowfall: could not change login item: \(error.localizedDescription)")
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func launchesAtLogin() -> Bool {
        return SMAppService.mainApp.status == .enabled
    }
}
