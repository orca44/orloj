import SwiftUI

struct PanelView: View {
    @ObservedObject var model: ClockModel

    var body: some View {
        // The panel itself only needs to tick once a second (or smoothly while a time-travel animation runs);
        // the dial and the star field run their own faster timelines.
        TimelineView(.animation(minimumInterval: model.isTweening ? 1.0 / 30 : 1, paused: !model.panelVisible)) { tl in
            PanelContent(model: model, now: model.now(tl.date))
        }
        // Pinned to the top so the panel can grow and shrink beneath the menu bar.
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct LiveDial: View {
    @ObservedObject var model: ClockModel
    let use24h: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !model.panelVisible || model.settingsOpen)) { tl in
            DialView(model: model, state: model.dialState(now: model.now(tl.date), use24h: use24h), size: PanelContent.dial)
        }
    }
}

enum Ink {
    static let primary = Color.white.opacity(0.92)
    static let secondary = Color.white.opacity(0.55)
    static let tertiary = Color.white.opacity(0.34)
    static let hairline = Color.white.opacity(0.08)
}

struct PanelContent: View {
    @ObservedObject var model: ClockModel
    let now: Date
    @AppStorage(Prefs.h24) private var use24h = false
    @AppStorage(Prefs.seconds) private var showSeconds = false
    @AppStorage(Prefs.weekday) private var showWeekday = true
    @AppStorage(Prefs.date) private var showDate = true
    @AppStorage(Prefs.weather) private var showWeather = true
    @AppStorage(Prefs.calendar) private var showCalendar = true

    static let width: CGFloat = 344
    static let dial: CGFloat = 300

    var body: some View {
        let shown = now.addingTimeInterval(model.currentOffset)
        let alt = Astro.sunAltitude(shown, lat: model.location.lat, lon: model.location.lon)
        let sky = Sky.color(alt)

        VStack(spacing: 0) {
            header(shown: shown)
                .padding(.leading, 20).padding(.trailing, 12).padding(.top, 16)
            LiveDial(model: model, use24h: use24h)
                .padding(.top, 8)
            statusLine(shown: shown, alt: alt, sky: sky)
                .padding(.top, 8)
            almanac(shown: shown)
                .padding(.horizontal, 14).padding(.top, 12)
            if showCalendar {
                CalendarView(model: model, shown: shown, now: now)
                    .padding(.horizontal, 14).padding(.top, 16)
            }
            if showWeather {
                attribution.padding(.top, 10).padding(.bottom, 8)
            } else {
                Color.clear.frame(height: 14)
            }
        }
        .blur(radius: model.settingsOpen ? 16 : 0)
        .opacity(model.settingsOpen ? 0.3 : 1)
        .allowsHitTesting(!model.settingsOpen)
        .frame(width: Self.width)
        .background(PanelBackground(sky: sky, darkness: Sky.darkness(alt), live: model.panelVisible && !model.settingsOpen))
        .overlay {
            if model.settingsOpen {
                SettingsSheet(model: model, now: now)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.38, bounce: 0.12), value: model.settingsOpen)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.11), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    // MARK: Header — where you are, and what the sky is doing there

    private func header(shown: Date) -> some View {
        let tz = TimeZone.autoupdatingCurrent
        let abbrev = tz.abbreviation(for: shown) ?? ""
        let w = showWeather ? model.weatherReading(at: shown) : nil
        let subline: String = {
            guard let w else {
                return tz.localizedName(for: tz.isDaylightSavingTime(for: shown) ? .daylightSaving : .standard, locale: .autoupdatingCurrent) ?? abbrev
            }
            return w.live ? "\(w.condition) · \(abbrev)" : "Forecast · \(w.condition)"
        }()

        return HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: model.location.precise ? "location.fill" : "globe")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Ink.tertiary)
                    Text(model.location.name)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Ink.primary)
                        .lineLimit(1)
                }
                Text(subline)
                    .font(.system(size: 11))
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 10)
            if let w { WeatherBadge(reading: w) }
            settingsButton
                .padding(.leading, 6)
        }
        .frame(height: 40)
        .animation(.easeOut(duration: 0.25), value: w?.live)
    }

    /// Open-Meteo's data is CC BY 4.0, and they ask for a link wherever it is shown.
    private var attribution: some View {
        HoverButton(radius: 6, action: { NSWorkspace.shared.open(WeatherClient.attributionURL) }) {
            Text(WeatherClient.attribution)
                .font(.system(size: 9.5))
                .foregroundStyle(Ink.tertiary)
                .padding(.horizontal, 6).padding(.vertical, 2)
        }
        .help(WeatherClient.attributionURL.absoluteString)
    }

    private var settingsButton: some View {
        HoverButton(action: { model.settingsOpen = true }) {
            Image(systemName: "gearshape")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Ink.tertiary)
                .frame(width: 26, height: 26)
        }
        .help("Settings")
    }

    // MARK: Status — the phase of the sky, what comes next, and the way home

    private func statusLine(shown: Date, alt: Double, sky: RGB) -> some View {
        let next = model.nextEvent(after: shown)
        return HStack(spacing: 7) {
            Circle()
                .fill(sky.lifted(0.2).color)
                .frame(width: 7, height: 7)
                .shadow(color: sky.lifted(0.1).color, radius: 4)
            Text(Sky.phase(alt))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Ink.primary)
            if let (name, date) = next {
                Text("\(name) in \(Fmt.until(date.timeIntervalSince(shown)))")
                    .font(.system(size: 12.5))
                    .monospacedDigit()
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
            if model.isTravelling {
                Button { model.returnToNow() } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.uturn.backward").font(.system(size: 9, weight: .bold))
                        Text("Now").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.black.opacity(0.85))
                    .padding(.horizontal, 9).frame(height: 20)
                    .background(Capsule().fill(Theme.amber.color))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.leading, 4)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .frame(height: 22)
        .animation(.spring(duration: 0.3, bounce: 0.25), value: model.isTravelling)
    }

    // MARK: Almanac — the day in four numbers

    private func almanac(shown: Date) -> some View {
        let day = model.day(for: shown)
        let moon = Astro.moon(shown)
        let cal = model.calendar
        let yesterday = model.day(for: cal.date(byAdding: .day, value: -1, to: shown) ?? shown)
        let daylightSub: String = {
            if day.daylight <= 60 { return "Polar night" }
            if day.daylight >= 86340 { return "Midnight sun" }
            return Fmt.delta(day.daylight - yesterday.daylight)
        }()
        func bare(_ d: Date?) -> String { d.map { Fmt.clock($0, h24: use24h).0 } ?? "—" }

        return HStack(spacing: 0) {
            AlmanacCell(label: "Sunrise", sub: "Dawn \(bare(day.civilDawn))") {
                Image(systemName: "sunrise.fill").foregroundStyle(Theme.amber.color)
            } value: { TimeLabel(date: day.sunrise, h24: use24h) }
            divider
            AlmanacCell(label: "Sunset", sub: "Dusk \(bare(day.civilDusk))") {
                Image(systemName: "sunset.fill").foregroundStyle(Color(red: 0.96, green: 0.52, blue: 0.47))
            } value: { TimeLabel(date: day.sunset, h24: use24h) }
            divider
            AlmanacCell(label: "Daylight", sub: daylightSub) {
                Image(systemName: "sun.max.fill").foregroundStyle(Color(red: 1, green: 0.85, blue: 0.5))
            } value: {
                Text(Fmt.duration(day.daylight)).font(.system(size: 15)).monospacedDigit()
            }
            .help(model.solsticeNote(shown).capitalizingFirst)
            divider
            AlmanacCell(label: "Moon", sub: moon.name) {
                MoonGlyph(phase: moon.phase, south: model.location.lat < 0)
            } value: {
                Text("\(Int((moon.illumination * 100).rounded()))%").font(.system(size: 15)).monospacedDigit()
            }
        }
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 1))
    }

    private var divider: some View {
        Rectangle().fill(Ink.hairline).frame(width: 1, height: 38)
    }
}

// MARK: - Small pieces

struct WeatherBadge: View {
    let reading: WeatherReading

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: reading.symbol)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 15))
                    .contentTransition(.symbolEffect(.replace))
                Text(reading.temp.map(Fmt.temp) ?? "\(Fmt.temp(reading.hi)) / \(Fmt.temp(reading.lo))")
                    .font(.system(size: reading.temp == nil ? 15 : 20, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(Ink.primary)
            }
            if reading.temp != nil, let hi = reading.hi, let lo = reading.lo {
                HStack(spacing: 5) {
                    Text("H \(Fmt.temp(hi))")
                    Text("L \(Fmt.temp(lo))").foregroundStyle(Ink.tertiary)
                }
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Ink.secondary)
            }
        }
        .help(reading.live ? "\(reading.condition) now" : "Forecast: \(reading.condition)")
    }
}

struct TimeLabel: View {
    let date: Date?
    let h24: Bool
    var size: CGFloat = 15

    var body: some View {
        let (t, ap) = date.map { Fmt.clock($0, h24: h24) } ?? ("—", nil)
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(t).font(.system(size: size)).monospacedDigit()
            if let ap {
                Text(ap).font(.system(size: size * 0.56, weight: .semibold)).foregroundStyle(Ink.secondary)
            }
        }
    }
}

struct AlmanacCell<Icon: View, Value: View>: View {
    let label: String
    let sub: String
    @ViewBuilder var icon: () -> Icon
    @ViewBuilder var value: () -> Value

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                icon().font(.system(size: 9)).frame(width: 11, height: 11)
                Text(label.uppercased())
                    .font(.system(size: 8.5, weight: .semibold)).tracking(0.8)
                    .foregroundStyle(Ink.tertiary)
            }
            value().foregroundStyle(Ink.primary)
            Text(sub)
                .font(.system(size: 9.5))
                .monospacedDigit()
                .foregroundStyle(Ink.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 3)
    }
}

struct MoonGlyph: View {
    let phase: Double
    let south: Bool
    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = min(size.width, size.height) / 2 - 0.5
            ctx.fill(Path(ellipseIn: CGRect(center: c, radius: r)), with: .color(Color(white: 0.24)))
            ctx.fill(MoonShape.path(center: c, r: r, phase: phase, south: south), with: .color(Theme.moonLit.color))
        }
    }
}

/// A plain button that lights up softly under the pointer.
struct HoverButton<Label: View>: View {
    var radius: CGFloat = 8
    let action: () -> Void
    var onHover: ((Bool) -> Void)? = nil
    @ViewBuilder var label: () -> Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            label()
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.white.opacity(hover ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in
            withAnimation(.easeOut(duration: 0.12)) { hover = h }
            onHover?(h)
        }
    }
}

extension String {
    var capitalizingFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Calendar: days → months → years

struct CalendarView: View {
    enum Mode: Int { case days, months, years }

    @ObservedObject var model: ClockModel
    let shown: Date
    let now: Date
    @State private var mode: Mode = CalendarView.debugMode
    @State private var browseYear = CalendarView.debugYear
    @State private var hoverMonth: Int? = CalendarView.debugHoverMonth

    /// Snapshot hooks.
    nonisolated(unsafe) static var debugMode: Mode = .days
    nonisolated(unsafe) static var debugYear = 0
    nonisolated(unsafe) static var debugHoverMonth: Int?

    static let gridHeight: CGFloat = 196

    private var cal: Calendar { model.calendar }

    var body: some View {
        VStack(spacing: 10) {
            titleBar
            ZStack {
                switch mode {
                case .days: days.transition(zoom)
                case .months: months.transition(zoom)
                case .years: years.transition(zoom)
                }
            }
            .frame(height: Self.gridHeight, alignment: .top)
        }
        .onChange(of: model.panelVisible) { _, visible in if !visible { mode = .days } }
    }

    private var zoom: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.06)),
                    removal: .opacity.combined(with: .scale(scale: 0.94)))
    }

    private func go(_ m: Mode, year: Int? = nil) {
        hoverMonth = nil
        withAnimation(.snappy(duration: 0.28)) {
            if let year { browseYear = year }
            mode = m
        }
    }

    // MARK: Title bar

    private var titleBar: some View {
        let shownYear = cal.component(.year, from: shown)
        let title: String
        switch mode {
        case .days: title = Fmt.template("MMMMy").string(from: shown)
        case .months: title = String(browseYear)
        case .years:
            let d = browseYear - browseYear % 10
            title = "\(d) – \(d + 9)"
        }
        return HStack(spacing: 2) {
            HoverButton(action: {
                switch mode {
                case .days: go(.months, year: shownYear)
                case .months: go(.years)
                case .years: go(.days)
                }
            }) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Ink.primary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Image(systemName: mode == .years ? "chevron.down" : "chevron.up.chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Ink.tertiary)
                }
                .padding(.horizontal, 6).frame(height: 24)
            }
            .help(mode == .days ? "Show months" : mode == .months ? "Show years" : "Back to days")
            .padding(.leading, -6)
            Spacer()
            nav("chevron.left") { step(-1) }
            HoverButton(action: {
                model.returnToNow()
                go(.days)
            }) {
                Circle()
                    .fill(model.isTravelling || mode != .days ? Theme.amber.color : Ink.tertiary)
                    .frame(width: 5, height: 5)
                    .frame(width: 22, height: 24)
            }
            .help("Today")
            nav("chevron.right") { step(1) }
        }
    }

    private func nav(_ icon: String, action: @escaping () -> Void) -> some View {
        HoverButton(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(Ink.secondary)
                .frame(width: 26, height: 24)
        }
    }

    private func step(_ k: Int) {
        switch mode {
        case .days: model.shiftMonths(k)
        case .months: withAnimation(.snappy(duration: 0.25)) { browseYear += k }
        case .years: withAnimation(.snappy(duration: 0.25)) { browseYear += 10 * k }
        }
    }

    // MARK: Days

    private var days: some View {
        let monthStart = cal.dateInterval(of: .month, for: shown)?.start ?? shown
        let count = cal.range(of: .day, in: .month, for: shown)?.count ?? 30
        let lead = (cal.component(.weekday, from: monthStart) - cal.firstWeekday + 7) % 7
        let symbols: [String] = {
            let s = cal.veryShortStandaloneWeekdaySymbols
            let f = cal.firstWeekday - 1
            return Array(s[f...] + s[..<f])
        }()
        let cols = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

        return VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(Array(symbols.enumerated()), id: \.offset) { _, s in
                    Text(s).font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Ink.tertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 16)
            LazyVGrid(columns: cols, spacing: 2) {
                ForEach(0..<42, id: \.self) { idx in
                    let d = idx - lead
                    if d >= 0 && d < count, let date = cal.date(byAdding: .day, value: d, to: monthStart) {
                        dayCell(date: date, number: d + 1)
                    } else {
                        Color.clear.frame(height: 27)
                    }
                }
            }
        }
    }

    private func dayCell(date: Date, number: Int) -> some View {
        let isToday = cal.isDate(date, inSameDayAs: now)
        let isShown = cal.isDate(date, inSameDayAs: shown)
        let weekend = cal.isDateInWeekend(date)
        let m0 = Astro.moon(date).phase
        let m1 = Astro.moon(date.addingTimeInterval(86400)).phase
        let fullMoon = m0 < 0.5 && m1 >= 0.5
        let newMoon = m1 < m0
        let fg: Color = isShown ? .black.opacity(0.85) : isToday ? Theme.amber.lifted(0.2).color : .white.opacity(weekend ? 0.45 : 0.82)

        return HoverButton(action: { model.jump(toDay: date) }) {
            Text("\(number)")
                .font(.system(size: 12, weight: isShown || isToday ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(fg)
                .frame(width: 30, height: 27)
                .background {
                    if isShown {
                        Circle().fill(Theme.amber.color).frame(width: 27, height: 27)
                    } else if isToday {
                        Circle().strokeBorder(Theme.amber.color.opacity(0.7), lineWidth: 1).frame(width: 27, height: 27)
                    }
                }
                .overlay(alignment: .bottom) {
                    if fullMoon || newMoon {
                        Circle()
                            .fill(fullMoon ? (isShown ? Color.black.opacity(0.6) : Theme.moonLit.color) : .clear)
                            .overlay(Circle().strokeBorder(isShown ? Color.black.opacity(0.6) : Theme.moonLit.color.opacity(0.75), lineWidth: 0.8))
                            .frame(width: 3.5, height: 3.5)
                            .offset(y: -2.5)
                    }
                }
                .frame(maxWidth: .infinity)
        }
        .help(fullMoon ? "Full moon" : newMoon ? "New moon" : "")
    }

    // MARK: Months

    private var months: some View {
        let shownYear = cal.component(.year, from: shown), shownMonth = cal.component(.month, from: shown)
        let nowYear = cal.component(.year, from: now), nowMonth = cal.component(.month, from: now)
        let names = cal.shortStandaloneMonthSymbols
        let yearStart = cal.date(from: DateComponents(year: browseYear, month: 1, day: 1)) ?? shown
        let curve = model.year(for: yearStart)

        return VStack(spacing: 6) {
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { col in
                        let m = row * 3 + col + 1
                        let mid = cal.date(from: DateComponents(year: browseYear, month: m, day: 15)) ?? yearStart
                        let i = min(curve.hours.count - 1, model.dayIndex(mid))
                        pickerCell(
                            title: names[m - 1],
                            selected: browseYear == shownYear && m == shownMonth,
                            current: browseYear == nowYear && m == nowMonth,
                            frac: curve.fraction(i),
                            onHover: { inside in
                                if inside { hoverMonth = m } else if hoverMonth == m { hoverMonth = nil }
                            }
                        ) {
                            model.jump(year: browseYear, month: m)
                            go(.days)
                        }
                        .overlay(alignment: tipAlignment(row: row, col: col)) {
                            if hoverMonth == m {
                                daylightTip(month: m, hours: curve.hours[i])
                                    .fixedSize()
                                    .offset(y: row == 3 ? -36 : 36)
                                    .transition(.opacity.combined(with: .offset(y: row == 3 ? 3 : -3)))
                                    .allowsHitTesting(false)
                            }
                        }
                        .zIndex(hoverMonth == m ? 1 : 0)
                    }
                }
                .zIndex(hoverMonth.map { ($0 - 1) / 3 == row } == true ? 1 : 0)
            }
        }
        .padding(.top, 2)
        .animation(.easeOut(duration: 0.14), value: hoverMonth)
    }

    /// Bubbles hang below their month (above it on the last row), kept inside the panel on the outer columns.
    private func tipAlignment(row: Int, col: Int) -> Alignment {
        switch (row == 3, col) {
        case (false, 0): return .bottomLeading
        case (false, 2): return .bottomTrailing
        case (false, _): return .bottom
        case (true, 0): return .topLeading
        case (true, 2): return .topTrailing
        case (true, _): return .top
        }
    }

    private func daylightTip(month: Int, hours: Double) -> some View {
        let name = cal.standaloneMonthSymbols[month - 1]
        let text: String = {
            if hours <= 0.01 { return "Polar night" }
            if hours >= 23.99 { return "Midnight sun" }
            return "\(Fmt.duration(hours * 3600)) of daylight"
        }()
        return HStack(spacing: 6) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.amber.color)
            Text("\(name) 15")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Ink.primary)
            Text(text)
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(Ink.secondary)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(Capsule().fill(Color(white: 0.13)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 8, y: 3)
    }

    // MARK: Years

    private var years: some View {
        let shownYear = cal.component(.year, from: shown)
        let nowYear = cal.component(.year, from: now)
        let decade = browseYear - browseYear % 10
        let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

        return LazyVGrid(columns: cols, spacing: 6) {
            ForEach((decade - 1)...(decade + 10), id: \.self) { y in
                pickerCell(title: String(y), selected: y == shownYear, current: y == nowYear,
                           dim: y < decade || y > decade + 9) {
                    go(.months, year: y)
                }
            }
        }
        .padding(.top, 2)
    }

    private func pickerCell(title: String, selected: Bool, current: Bool, frac: Double? = nil, dim: Bool = false,
                            onHover: ((Bool) -> Void)? = nil, action: @escaping () -> Void) -> some View {
        HoverButton(radius: 12, action: action, onHover: onHover) {
            VStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 13, weight: selected || current ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(selected ? .black.opacity(0.85) : current ? Theme.amber.lifted(0.2).color : .white.opacity(dim ? 0.3 : 0.82))
                if let frac {
                    // How long the days are that month: the seasons at a glance.
                    Capsule()
                        .fill(selected ? Color.black.opacity(0.35) : Theme.amber.color.opacity(0.45))
                        .frame(width: 6 + 30 * frac, height: 2.5)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 41)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.amber.color)
                } else if current {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.amber.color.opacity(0.6), lineWidth: 1)
                } else {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.025))
                }
            }
        }
    }
}

// MARK: - Background

struct PanelBackground: View {
    let sky: RGB
    let darkness: Double
    let live: Bool

    var body: some View {
        ZStack {
            Theme.ink.color
            RadialGradient(colors: [sky.color.opacity(0.38), sky.color.opacity(0.07), .clear],
                           center: UnitPoint(x: 0.5, y: 0.0), startRadius: 0, endRadius: 500)
            TimelineView(.animation(minimumInterval: 1.0 / 12, paused: !live || darkness < 0.01)) { tl in
                stars(t: tl.date.timeIntervalSinceReferenceDate)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .center, endPoint: .bottom)
        }
    }

    private func stars(t: Double) -> some View {
        Canvas { ctx, size in
            guard darkness > 0.01 else { return }
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func rnd() -> Double {
                seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
                return Double(seed % 10_000) / 10_000
            }
            for _ in 0..<110 {
                let x = rnd() * size.width, y = pow(rnd(), 1.6) * size.height * 0.44
                let r = 0.35 + rnd() * 0.9
                let tw = 0.55 + 0.45 * sin(t * (0.6 + rnd() * 1.8) + rnd() * 6.28)
                let fade = 1 - y / (size.height * 0.46)
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                         with: .color(.white.opacity(darkness * tw * fade * 0.75)))
            }
        }
    }
}
