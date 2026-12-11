import Foundation

enum Prefs {
    static let seconds = "showSeconds"
    static let h24 = "use24h"
    static let weekday = "showWeekday"
    static let date = "showDate"
    static let precise = "usePreciseLocation"
    static let weather = "showWeather"
    static let calendar = "showCalendar"

    static func register() {
        UserDefaults.standard.register(defaults: [
            seconds: false, h24: Fmt.prefers24h, weekday: true, date: true, precise: false, weather: true, calendar: true,
        ])
    }
}

enum Fmt {
    private static var cache: [String: DateFormatter] = [:]

    static func template(_ t: String) -> DateFormatter {
        if let f = cache["t:" + t] { return f }
        let f = DateFormatter()
        f.locale = .autoupdatingCurrent
        f.timeZone = .autoupdatingCurrent
        f.setLocalizedDateFormatFromTemplate(t)
        cache["t:" + t] = f
        return f
    }

    static func fixed(_ format: String) -> DateFormatter {
        if let f = cache["f:" + format] { return f }
        let f = DateFormatter()
        f.locale = .autoupdatingCurrent
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = format
        cache["f:" + format] = f
        return f
    }

    static func resetCache() { cache.removeAll() }

    static var prefers24h: Bool {
        !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
    }

    /// ("10:42", "AM") — the meridiem is returned separately so it can be typeset small.
    static func clock(_ d: Date, h24: Bool, seconds: Bool = false) -> (String, String?) {
        let base = h24 ? "HH:mm" : "h:mm"
        let t = fixed(seconds ? base + ":ss" : base).string(from: d)
        if h24 { return (t, nil) }
        let f = fixed("h")
        let hour = Calendar.autoupdatingCurrent.component(.hour, from: d)
        return (t, hour < 12 ? f.amSymbol : f.pmSymbol)
    }

    static func short(_ d: Date?, h24: Bool) -> String {
        guard let d else { return "—" }
        let (t, ap) = clock(d, h24: h24)
        return ap.map { "\(t) \($0)" } ?? t
    }

    static func duration(_ s: TimeInterval) -> String {
        let m = Int((s / 60).rounded())
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }

    static func delta(_ s: TimeInterval) -> String {
        let sign = s < 0 ? "−" : "+"
        let v = Int(abs(s).rounded())
        return v >= 60 ? "\(sign)\(v / 60)m \(v % 60)s" : "\(sign)\(v)s"
    }

    static func until(_ s: TimeInterval) -> String {
        let m = Int(ceil(s / 60))
        if m < 1 { return "now" }
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
    }

    static func temp(_ t: Double?) -> String {
        guard let t else { return "—" }
        return "\(Int(t.rounded()))°"
    }

    static func travel(_ s: TimeInterval) -> String {
        let sign = s < 0 ? "−" : "+"
        let total = Int(abs(s) / 60)
        let d = total / 1440, h = (total % 1440) / 60, m = total % 60
        if d >= 1 { return h > 0 ? "\(sign)\(d)d \(h)h" : "\(sign)\(d)d" }
        if h >= 1 { return m > 0 ? "\(sign)\(h)h \(m)m" : "\(sign)\(h)h" }
        return "\(sign)\(m)m"
    }
}
