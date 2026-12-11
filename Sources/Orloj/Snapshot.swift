import AppKit
import SwiftUI

/// Headless rendering for the app icon and for visual checks:
///   Orloj --snapshot out.png [--at 2026-06-21T19:45] [--lat 50.08 --lon 14.42] [--hover 1000] [--travel 3600]
///                            [--weather] [--calendar months|years]
///   Orloj --icon out.png [--at …]
///   Orloj --orb out.png
@MainActor
enum Snapshot {
    static var active = false

    static func run(_ args: [String]) {
        active = true
        Prefs.register()
        func val(_ k: String) -> String? {
            guard let i = args.firstIndex(of: k), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let model = ClockModel.shared
        if let at = val("--at") {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd'T'HH:mm"
            if let d = f.date(from: at) { model.skew = d.timeIntervalSinceNow }
        }
        if let lat = val("--lat").flatMap(Double.init), let lon = val("--lon").flatMap(Double.init) {
            model.location = GeoLocation(lat: lat, lon: lon, name: val("--name") ?? "Somewhere", precise: true)
        }
        if let h = val("--hover").flatMap(Double.init) { model.hoverMinute = h }
        if let t = val("--travel").flatMap(Double.init) { model.shift(by: t) }
        model.panelVisible = true
        if args.contains("--no-calendar") { UserDefaults.standard.register(defaults: [Prefs.calendar: false]) }
        if args.contains("--settings") { model.settingsOpen = true }
        if let m = val("--calendar") {
            CalendarView.debugMode = m == "years" ? .years : .months
            CalendarView.debugYear = model.calendar.component(.year, from: model.now().addingTimeInterval(model.targetOffset))
            CalendarView.debugHoverMonth = val("--hover-month").flatMap(Int.init)
        }
        if args.contains("--weather") {
            model.refreshWeather(force: true)
            let deadline = Date().addingTimeInterval(15)
            while model.weather == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            if model.weather == nil { print("weather: no data") }
        }

        if let out = val("--snapshot") {
            write(ImageRenderer(content: PanelView(model: model)), scale: 2, to: out)
        }
        if let out = val("--icon") {
            write(ImageRenderer(content: IconView(model: model)), scale: 1, to: out)
        }
        if let out = val("--orb") { orbStrip(model: model, to: out) }
    }

    private static func write<V: View>(_ r: ImageRenderer<V>, scale: CGFloat, to path: String) {
        r.scale = scale
        guard let cg = r.cgImage else { print("render failed"); return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("wrote \(path) \(cg.width)x\(cg.height)")
    }

    /// Mock menu bars (dark and light) to check the status item at 6×.
    private static func orbStrip(model: ClockModel, to path: String) {
        let scale: CGFloat = 6
        let w: CGFloat = 230, h: CGFloat = 24
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * scale), pixelsHigh: Int(h * 2 * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = NSSize(width: w, height: h * 2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let now = model.now()
        let day = model.day(for: now)
        let alt = Astro.sunAltitude(now, lat: model.location.lat, lon: model.location.lon)
        for (i, dark) in [true, false].enumerated() {
            let y = CGFloat(1 - i) * h
            (dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
            NSRect(x: 0, y: y, width: w, height: h).fill()
            let img = StatusOrb.image(day: day, minute: model.minuteOfDay(now), sunAlt: alt, dark: dark)
            img.draw(in: NSRect(x: 10, y: y + 4, width: 16, height: 16))
            let t = NSMutableAttributedString(attributedString: AppDelegate.title(for: now))
            t.addAttribute(.foregroundColor, value: dark ? NSColor.white : NSColor.black, range: NSRange(location: 0, length: t.length))
            t.draw(at: NSPoint(x: 28, y: y + 4))
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }
}

struct IconView: View {
    @ObservedObject var model: ClockModel

    var body: some View {
        let now = model.now()
        let day = model.day(for: now)
        let alt = Astro.sunAltitude(now, lat: model.location.lat, lon: model.location.lon)
        let state = DialState(
            shown: now, minute: model.minuteOfDay(now), seconds: 0, day: day, year: model.year(for: now),
            yearIndex: model.dayIndex(now), todayIndex: nil, moon: Astro.moon(now), sunAlt: alt,
            south: model.location.lat < 0, hoverMinute: nil, use24h: true, minimal: true)
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.10, green: 0.11, blue: 0.20), Theme.ink.color],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 3))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.5), radius: 20, y: 12)
            DialFace(state: state).frame(width: 740, height: 740)
        }
        .frame(width: 1024, height: 1024)
    }
}
