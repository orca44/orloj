import AppKit
import SwiftUI
import ServiceManagement
import Combine

final class OrlojPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        isMovable = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]
    }
    override var canBecomeKey: Bool { true }
}

final class FirstMouseHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panel: OrlojPanel?
    private var panelSize: NSSize = .zero
    private var timer: Timer?
    private var monitors: [Any] = []
    private var scrollY: CGFloat = 0
    private var scrollX: CGFloat = 0
    private var sections = (calendar: true, settings: false)   // what the panel was last measured with
    private var calendarObservation: NSKeyValueObservation?
    private var settingsObservation: AnyCancellable?
    private let model = ClockModel.shared

    func applicationDidFinishLaunching(_ note: Notification) {
        Prefs.register()
        sections = panelSections
        // KVO also catches changes made from outside the app (e.g. `defaults write`).
        calendarObservation = UserDefaults.standard.observe(\.showCalendar) { _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.updatePanelSize() } }
        }
        // @Published fires before the value changes; hop to the next turn of the main queue to measure the new state.
        settingsObservation = model.$settingsOpen.removeDuplicates().receive(on: DispatchQueue.main).sink { _ in
            MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.updatePanelSize() }
        }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "OrlojClock"
        if let b = statusItem.button {
            b.target = self
            b.action = #selector(clicked(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
            b.imagePosition = .imageLeading
            b.setAccessibilityLabel("Orloj clock")
        }
        LocationService.shared.onUpdate = { [weak self] in
            self?.model.location = LocationStore.current()
            self?.refresh()
        }
        if UserDefaults.standard.bool(forKey: Prefs.precise) { LocationService.shared.enable(fromUser: false) }

        let nc = NotificationCenter.default
        let wc = NSWorkspace.shared.notificationCenter
        for name in [Notification.Name.NSSystemTimeZoneDidChange, .NSSystemClockDidChange, .NSCalendarDayChanged] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.timeContextChanged() }
            }
        }
        wc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.timeContextChanged() }
        }
        nc.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh(); self?.scheduleTick(); self?.model.refreshWeather(); self?.updatePanelSize()
            }
        }
        refresh()
        scheduleTick()
        model.refreshWeather()
    }

    private func timeContextChanged() {
        NSTimeZone.resetSystemTimeZone()
        Fmt.resetCache()
        model.clearCaches()
        if !model.location.precise { model.location = LocationStore.current() }
        model.refreshWeather(force: true)
        refresh()
        scheduleTick()
    }

    // MARK: Menu bar

    private func scheduleTick() {
        timer?.invalidate()
        let now = Date()
        let step: Double = UserDefaults.standard.bool(forKey: Prefs.seconds) ? 1 : 60
        let t = now.timeIntervalSince1970
        let next = Date(timeIntervalSince1970: (floor(t / step) + 1) * step + 0.002)
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
                self?.scheduleTick()
                self?.model.refreshWeather()   // no-op unless the last report is stale
            }
        }
        timer.tolerance = step == 1 ? 0.05 : 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refresh() {
        guard let button = statusItem?.button else { return }
        let now = Date()
        let day = model.day(for: now)
        let alt = Astro.sunAltitude(now, lat: model.location.lat, lon: model.location.lon)
        let dark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        button.image = StatusOrb.image(day: day, minute: model.minuteOfDay(now), sunAlt: alt, dark: dark)
        button.attributedTitle = Self.title(for: now)
        button.toolTip = "\(Sky.phase(alt)) · \(Fmt.template("EEEEyMMMMd").string(from: now))"
    }

    static func title(for now: Date) -> NSAttributedString {
        let d = UserDefaults.standard
        let size = NSFont.menuBarFont(ofSize: 0).pointSize
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
        let small = NSFont.systemFont(ofSize: size - 3.5, weight: .semibold)
        let s = NSMutableAttributedString()
        let template: String? = switch (d.bool(forKey: Prefs.weekday), d.bool(forKey: Prefs.date)) {
        case (true, true): "EEEMMMd"
        case (true, false): "EEE"
        case (false, true): "MMMd"
        default: nil
        }
        s.append(NSAttributedString(string: " ", attributes: [.font: font]))
        if let template {
            let ds = Fmt.template(template).string(from: now).replacingOccurrences(of: ",", with: "")
            s.append(NSAttributedString(string: ds + "  ", attributes: [.font: font]))
        }
        let (t, ap) = Fmt.clock(now, h24: d.bool(forKey: Prefs.h24), seconds: d.bool(forKey: Prefs.seconds))
        s.append(NSAttributedString(string: t, attributes: [.font: font]))
        if let ap {
            s.append(NSAttributedString(string: " " + ap, attributes: [.font: small, .kern: 0.4]))
        }
        return s
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true {
            showMenu()
        } else if panel?.isVisible == true {
            hidePanel()
        } else {
            showPanel()
        }
    }

    private func showMenu() {
        hidePanel()
        let d = UserDefaults.standard
        let menu = NSMenu()
        func toggle(_ title: String, _ key: String) {
            let item = NSMenuItem(title: title, action: #selector(toggleDefault(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = key
            item.state = d.bool(forKey: key) ? .on : .off
            menu.addItem(item)
        }
        toggle("Show Seconds", Prefs.seconds)
        toggle("24-Hour Time", Prefs.h24)
        toggle("Show Weekday", Prefs.weekday)
        toggle("Show Date", Prefs.date)
        menu.addItem(.separator())
        toggle("Show Weather", Prefs.weather)
        toggle("Show Calendar", Prefs.calendar)
        let loc = NSMenuItem(title: "Use Precise Location", action: #selector(togglePrecise), keyEquivalent: "")
        loc.target = self
        loc.state = d.bool(forKey: Prefs.precise) ? .on : .off
        menu.addItem(loc)
        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let quit = NSMenuItem(title: "Quit Orloj", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        if let b = statusItem.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: b.bounds.height + 5), in: b)
        }
    }

    @objc private func toggleDefault(_ item: NSMenuItem) {
        guard let key = item.representedObject as? String else { return }
        UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: key), forKey: key)
    }

    @objc private func openSettings() {
        showPanel()
        model.settingsOpen = true
    }

    @objc private func togglePrecise() {
        UserDefaults.standard.bool(forKey: Prefs.precise) ? LocationService.shared.disable() : LocationService.shared.enable()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert()
            a.messageText = "Couldn’t change Launch at Login"
            a.informativeText = "Move Orloj.app into your Applications folder and try again.\n\n\(error.localizedDescription)"
            a.runModal()
        }
    }

    // MARK: Panel

    private func makePanel() -> OrlojPanel {
        let p = OrlojPanel()
        let host = FirstMouseHostingView(rootView: PanelView(model: model))
        panelSize = host.fittingSize
        host.sizingOptions = []   // the panel has a fixed size; skip per-frame intrinsic-size layout passes
        host.frame.size = panelSize
        p.contentView = host
        p.setContentSize(panelSize)
        return p
    }

    /// What changes the panel's height: the calendar, and the settings sheet when it's taller than the clock.
    private var panelSections: (calendar: Bool, settings: Bool) {
        (UserDefaults.standard.bool(forKey: Prefs.calendar), model.settingsOpen)
    }

    /// The panel has a fixed size (see makePanel); re-measure it when a section is shown or hidden,
    /// keeping its top edge pinned under the menu bar.
    private func updatePanelSize() {
        let now = panelSections
        guard now != sections else { return }
        sections = now
        guard let p = panel else { return }
        let size = NSHostingView(rootView: PanelView(model: model)).fittingSize
        guard size.height > 0, size != panelSize else { return }
        panelSize = size
        var f = p.frame
        f.origin.y = f.maxY - size.height
        f.size = size
        guard p.isVisible else { p.setFrame(f, display: false); return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.3
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            p.animator().setFrame(f, display: true)
        }, completionHandler: { p.invalidateShadow() })
    }

    private func showPanel() {
        let p = panel ?? makePanel()
        panel = p
        model.reset()
        model.panelVisible = true
        model.refreshWeather()
        guard let button = statusItem.button, let bw = button.window else { return }
        let size = panelSize
        let anchor = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = bw.screen ?? NSScreen.main
        let vis = screen?.visibleFrame ?? .zero
        var x = anchor.midX - size.width / 2
        x = min(max(x, vis.minX + 8), vis.maxX - size.width - 8)
        let y = anchor.minY - size.height - 6
        let final = NSRect(x: x, y: y, width: size.width, height: size.height)
        p.setFrame(final.offsetBy(dx: 0, dy: 8), display: false)
        p.alphaValue = 0
        p.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().alphaValue = 1
            p.animator().setFrame(final, display: true)
        }
        p.invalidateShadow()
        installMonitors()
    }

    private func hidePanel() {
        guard let p = panel, p.isVisible else { return }
        removeMonitors()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            p.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                p.orderOut(nil)
                self.model.panelVisible = false
                self.model.reset()
            }
        })
    }

    private func installMonitors() {
        removeMonitors()
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.hidePanel() }
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            let handled = MainActor.assumeIsolated { self?.handleKey(e) ?? false }
            return handled ? nil : e
        }) { monitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, e.window === self.panel else { return false }
                self.handleScroll(e)
                return true
            }
            return handled ? nil : e
        }) { monitors.append(m) }
    }

    private func removeMonitors() {
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
    }

    private func handleKey(_ e: NSEvent) -> Bool {
        guard panel?.isKeyWindow == true else { return false }
        let fine = e.modifierFlags.contains(.option)
        switch e.keyCode {
        case 53:                                                                     // esc
            if model.settingsOpen { model.settingsOpen = false }
            else if model.isTravelling { model.returnToNow() }
            else { hidePanel() }
        case _ where model.settingsOpen && !e.modifierFlags.contains(.command):
            return false
        case 123: model.shift(by: fine ? -600 : -3600)                               // ←
        case 124: model.shift(by: fine ? 600 : 3600)                                 // →
        case 125: model.shift(by: 86400)                                             // ↓
        case 126: model.shift(by: -86400)                                            // ↑
        case 36, 76: model.returnToNow()                                             // return
        default:
            if e.charactersIgnoringModifiers == "t" || e.charactersIgnoringModifiers == "n" { model.returnToNow(); return true }
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "w" { hidePanel(); return true }
            if e.modifierFlags.contains(.command), e.charactersIgnoringModifiers == "q" { NSApp.terminate(nil); return true }
            return false
        }
        return true
    }

    /// Vertical scroll travels through days (the seasons); horizontal scroll travels through hours.
    private func handleScroll(_ e: NSEvent) {
        guard !model.settingsOpen else { return }
        let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 12
        if e.phase == .began { scrollX = 0; scrollY = 0 }
        scrollY += e.scrollingDeltaY * k
        scrollX += e.scrollingDeltaX * k
        let dayStep: CGFloat = 9
        while abs(scrollY) >= dayStep {
            let dir: Double = scrollY > 0 ? -1 : 1
            model.shift(by: dir * 86400)
            scrollY -= scrollY > 0 ? dayStep : -dayStep
        }
        if abs(scrollX) >= 1 {
            model.shift(by: Double(-scrollX) * 120)
            scrollX = 0
        }
    }
}

extension UserDefaults {
    /// Key-value observable mirror of `Prefs.calendar`.
    @objc dynamic var showCalendar: Bool { bool(forKey: Prefs.calendar) }
}
