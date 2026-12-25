import SwiftUI

@MainActor
final class ClockModel: ObservableObject {
    static let shared = ClockModel()

    @Published var location: GeoLocation {
        didSet { if oldValue != location { clearCaches(); refreshWeather(force: true) } }
    }
    @Published private(set) var weather: WeatherReport?
    @Published var hoverMinute: Double?
    @Published var panelVisible = false
    @Published var settingsOpen = false

    /// Only used for snapshots: shifts "now".
    var skew: TimeInterval = 0

    private var target: TimeInterval = 0
    private var tween: (from: TimeInterval, to: TimeInterval, start: Date, duration: Double)?
    private var weatherTask: Task<Void, Never>?
    /// After a failed fetch, wait before trying again: 1, 2, 4 … up to 30 minutes.
    private var weatherFailures = 0
    private var weatherRetryAt: Date?
    private var dayCache: [Date: DayInfo] = [:]
    private var yearCache: [Date: YearCurve] = [:]

    var calendar: Calendar { Calendar.autoupdatingCurrent }

    init() { location = LocationStore.current() }

    func now(_ d: Date = Date()) -> Date { d.addingTimeInterval(skew) }

    // MARK: Time travel

    var currentOffset: TimeInterval {
        guard let t = tween else { return target }
        let p = min(1, Date().timeIntervalSince(t.start) / t.duration)
        if p >= 1 {
            // Tween finished: drop it and let observers drop back to their slow tick.
            tween = nil
            DispatchQueue.main.async { [weak self] in self?.objectWillChange.send() }
            return t.to
        }
        let e = p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2
        return t.from + (t.to - t.from) * e
    }

    var targetOffset: TimeInterval { target }
    var isTweening: Bool { tween != nil }
    var isTravelling: Bool { abs(target) >= 60 }

    func shift(by delta: TimeInterval) {
        let cur = currentOffset
        tween = nil
        target = cur + delta
        objectWillChange.send()
    }

    func animate(to offset: TimeInterval) {
        let cur = currentOffset
        let dist = abs(offset - cur)
        tween = (cur, offset, Date(), 0.55 + min(0.65, log10(1 + dist / 3600) * 0.22))
        target = offset
        objectWillChange.send()
    }

    func returnToNow() { animate(to: 0) }

    func reset() {
        tween = nil
        target = 0
        hoverMinute = nil
        settingsOpen = false
    }

    /// Move the displayed time so that it sits at `m` minutes into the (displayed) day, taking the short way round.
    func scrub(toMinute m: Double) {
        let cur = currentOffset
        let shown = now().addingTimeInterval(cur)
        var d = m - minuteOfDay(shown)
        while d > 720 { d -= 1440 }
        while d <= -720 { d += 1440 }
        tween = nil
        target = cur + d * 60
        objectWillChange.send()
    }

    func jump(toDay day: Date) {
        let n = now()
        let shown = n.addingTimeInterval(target)
        let tod = shown.timeIntervalSince(calendar.startOfDay(for: shown))
        let dest = calendar.startOfDay(for: day).addingTimeInterval(tod)
        animate(to: dest.timeIntervalSince(n))
    }

    /// Travel to the same day and time in another month/year (day clamped to the month's length).
    func jump(year: Int, month: Int) {
        let n = now()
        let shown = n.addingTimeInterval(target)
        var c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: shown)
        c.year = year
        c.month = month
        c.day = 1
        guard let first = calendar.date(from: c) else { return }
        let len = calendar.range(of: .day, in: .month, for: first)?.count ?? 28
        c.day = min(calendar.component(.day, from: shown), len)
        guard let dest = calendar.date(from: c) else { return }
        animate(to: dest.timeIntervalSince(n))
    }

    func shiftMonths(_ k: Int) {
        let n = now()
        let shown = n.addingTimeInterval(target)
        guard let dest = calendar.date(byAdding: .month, value: k, to: shown) else { return }
        animate(to: dest.timeIntervalSince(n))
    }

    // MARK: Weather

    func refreshWeather(force: Bool = false) {
        guard UserDefaults.standard.bool(forKey: Prefs.weather) else {
            weatherTask?.cancel()
            weatherTask = nil
            if weather != nil { weather = nil }
            return
        }
        if let w = weather, w.lat == location.lat, w.lon == location.lon, !force,
           Date().timeIntervalSince(w.fetched) < 20 * 60 { return }
        if weatherTask != nil && !force { return }
        if !force, let retry = weatherRetryAt, Date() < retry { return }
        weatherTask?.cancel()
        let loc = location
        weatherTask = Task { [weak self] in
            let report = try? await WeatherClient.fetch(lat: loc.lat, lon: loc.lon)
            guard let self, !Task.isCancelled else { return }
            if let report {
                self.weatherFailures = 0
                self.weatherRetryAt = nil
                if self.location.lat == loc.lat, self.location.lon == loc.lon { self.weather = report }
            } else {
                self.weatherFailures += 1
                let wait = min(30 * 60, 60 * pow(2, Double(min(self.weatherFailures - 1, 5))))
                self.weatherRetryAt = Date().addingTimeInterval(wait)
            }
            self.weatherTask = nil
        }
    }

    func weatherReading(at date: Date) -> WeatherReading? {
        guard let w = weather, w.lat == location.lat, w.lon == location.lon else { return nil }
        return w.reading(at: date, now: now(), calendar: calendar)
    }

    // MARK: Astronomy

    func dialState(now: Date, use24h: Bool) -> DialState {
        let shown = now.addingTimeInterval(currentOffset)
        let cal = calendar
        let sameYear = cal.isDate(now, equalTo: shown, toGranularity: .year)
        return DialState(
            shown: shown, minute: minuteOfDay(shown),
            seconds: Double(cal.component(.second, from: shown)) + shown.timeIntervalSince1970.truncatingRemainder(dividingBy: 1),
            day: day(for: shown), year: year(for: shown), yearIndex: dayIndex(shown),
            todayIndex: sameYear ? dayIndex(now) : nil,
            moon: Astro.moon(shown), sunAlt: Astro.sunAltitude(shown, lat: location.lat, lon: location.lon),
            south: location.lat < 0, hoverMinute: hoverMinute, use24h: use24h)
    }

    func minuteOfDay(_ d: Date) -> Double { d.timeIntervalSince(calendar.startOfDay(for: d)) / 60 }

    func day(for date: Date) -> DayInfo {
        let start = calendar.startOfDay(for: date)
        if let d = dayCache[start] { return d }
        if dayCache.count > 600 { dayCache.removeAll() }
        let info = Astro.dayInfo(start: start, lat: location.lat, lon: location.lon)
        dayCache[start] = info
        return info
    }

    func year(for date: Date) -> YearCurve {
        let start = calendar.dateInterval(of: .year, for: date)?.start ?? calendar.startOfDay(for: date)
        if let y = yearCache[start] { return y }
        let n = calendar.range(of: .day, in: .year, for: date)?.count ?? 365
        var hours: [Double] = []
        for i in 0..<n {
            let noon = start.addingTimeInterval(Double(i) * 86400 + 12 * 3600)
            hours.append(Astro.daylightHours(noon: noon, lat: location.lat))
        }
        let minIdx = hours.indices.min { hours[$0] < hours[$1] } ?? 0
        let maxIdx = hours.indices.max { hours[$0] < hours[$1] } ?? 0
        let y = YearCurve(start: start, hours: hours, minH: hours[minIdx], maxH: hours[maxIdx], minIdx: minIdx, maxIdx: maxIdx)
        yearCache[start] = y
        return y
    }

    func dayIndex(_ d: Date) -> Int { (calendar.ordinality(of: .day, in: .year, for: d) ?? 1) - 1 }

    func nextEvent(after d: Date) -> (String, Date)? {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: d) ?? d.addingTimeInterval(86400)
        for info in [day(for: d), day(for: tomorrow)] {
            if let e = info.events.first(where: { $0.1 > d }) { return e }
        }
        return nil
    }

    func solsticeNote(_ d: Date) -> String {
        let y = year(for: d)
        guard y.maxH - y.minH > 0.15 else { return "steady all year" }
        let i = dayIndex(d), n = y.hours.count
        let toMin = (y.minIdx - i + n) % n, toMax = (y.maxIdx - i + n) % n
        if toMin == 0 { return "shortest day" }
        if toMax == 0 { return "longest day" }
        return toMin < toMax ? "shortest in \(toMin)d" : "longest in \(toMax)d"
    }

    func clearCaches() {
        dayCache.removeAll()
        yearCache.removeAll()
    }
}
