import SwiftUI
import ServiceManagement

/// Settings, drawn inside the panel: slides up over the (blurred, paused) clock.
struct SettingsSheet: View {
    @ObservedObject var model: ClockModel
    let now: Date
    @AppStorage(Prefs.h24) private var use24h = false
    @AppStorage(Prefs.seconds) private var showSeconds = false
    @AppStorage(Prefs.weekday) private var showWeekday = true
    @AppStorage(Prefs.date) private var showDate = true
    @AppStorage(Prefs.weather) private var showWeather = true
    @AppStorage(Prefs.calendar) private var showCalendar = true
    @AppStorage(Prefs.precise) private var precise = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Settings")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Ink.primary)
                Spacer()
                Button { model.settingsOpen = false } label: {
                    Text("Done")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.black.opacity(0.85))
                        .padding(.horizontal, 12).frame(height: 22)
                        .background(Capsule().fill(Theme.amber.color))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.bottom, 16)

            section("Menu bar") {
                VStack(spacing: 8) {
                    MenuBarPreview(model: model, now: now)
                    HStack(spacing: 6) {
                        Chip(title: "Weekday", isOn: $showWeekday)
                        Chip(title: "Date", isOn: $showDate)
                        Chip(title: "Seconds", isOn: $showSeconds)
                        Chip(title: "24-hour", isOn: $use24h)
                    }
                }
            }

            section("Panel") {
                Group {
                    row("cloud.sun.fill", tint: Color(red: 0.45, green: 0.7, blue: 1), "Weather",
                        sub: "Now, and the week ahead", isOn: $showWeather)
                    hairline
                    row("calendar", tint: Color(red: 1, green: 0.45, blue: 0.42), "Calendar",
                        sub: "Days, months and years", isOn: $showCalendar)
                }
                .grouped()
            }

            section("General") {
                Group {
                    row("location.fill", tint: Color(red: 0.35, green: 0.62, blue: 1), "Precise Location",
                        sub: precise ? model.location.name : "Approximate, from your time zone",
                        isOn: Binding(get: { precise },
                                      set: { $0 ? LocationService.shared.enable() : LocationService.shared.disable() }))
                    hairline
                    row("power", tint: Color(red: 0.45, green: 0.85, blue: 0.55), "Launch at Login",
                        sub: loginError ? "Move Orloj to Applications first" : "Start Orloj when you log in",
                        subTint: loginError ? Color(red: 1, green: 0.55, blue: 0.5) : nil,
                        isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                }
                .grouped()
            }

            Spacer(minLength: 0)

            HStack {
                HoverButton(action: { NSApp.terminate(nil) }) {
                    HStack(spacing: 5) {
                        Image(systemName: "power").font(.system(size: 10, weight: .semibold))
                        Text("Quit Orloj").font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(Ink.secondary)
                    .padding(.horizontal, 8).frame(height: 24)
                }
                .padding(.leading, -8)
                Spacer()
                Text("Orloj \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Ink.tertiary)
            }
        }
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.ink.color.opacity(0.55))
        .contentShape(Rectangle())
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = false
        } catch {
            loginError = true
        }
        withAnimation(.spring(duration: 0.25, bounce: 0.3)) {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    // MARK: Building blocks

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold)).tracking(1)
                .foregroundStyle(Ink.tertiary)
                .padding(.leading, 4)
            content()
        }
        .padding(.bottom, 16)
    }

    private var hairline: some View {
        Rectangle().fill(Ink.hairline).frame(height: 1).padding(.leading, 46)
    }

    private func row(_ icon: String, tint: Color, _ title: String, sub: String, subTint: Color? = nil,
                     isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.opacity(0.16)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.primary)
                    Text(sub).font(.system(size: 10.5)).foregroundStyle(subTint ?? Ink.secondary).lineLimit(1)
                }
            }
        }
        .toggleStyle(PillToggleStyle())
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}

private extension View {
    func grouped() -> some View {
        VStack(spacing: 0) { self }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 1))
    }
}

/// What the menu bar item will look like with the current choices.
struct MenuBarPreview: View {
    @ObservedObject var model: ClockModel
    let now: Date

    var body: some View {
        let day = model.day(for: now)
        let alt = Astro.sunAltitude(now, lat: model.location.lat, lon: model.location.lon)
        let orb = StatusOrb.image(day: day, minute: model.minuteOfDay(now), sunAlt: alt, dark: true)
        let title = (try? AttributedString(AppDelegate.title(for: now), including: \.appKit)) ?? AttributedString("")
        HStack(spacing: 0) {
            Text("Preview")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Ink.tertiary)
            Spacer(minLength: 8)
            HStack(spacing: 1) {
                Image(nsImage: orb)
                Text(title).foregroundStyle(.white).lineLimit(1)
            }
            .padding(.horizontal, 7).frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(0.1)))
            .animation(.snappy(duration: 0.2), value: title)
        }
        .padding(.leading, 12).padding(.trailing, 6)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.black.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 1))
    }
}

struct Chip: View {
    let title: String
    @Binding var isOn: Bool
    @State private var hover = false

    var body: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { isOn.toggle() } } label: {
            HStack(spacing: 4) {
                if isOn {
                    Image(systemName: "checkmark").font(.system(size: 8.5, weight: .heavy))
                        .transition(.scale.combined(with: .opacity))
                }
                Text(title).font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(isOn ? Theme.amber.lifted(0.3).color : Ink.secondary)
            .frame(maxWidth: .infinity).frame(height: 28)
            .background(Capsule().fill(isOn ? Theme.amber.color.opacity(0.16) : .white.opacity(hover ? 0.08 : 0.045)))
            .overlay(Capsule().strokeBorder(isOn ? Theme.amber.color.opacity(0.55) : .white.opacity(0.08), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct PillToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(duration: 0.25, bounce: 0.3)) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: 10) {
                configuration.label
                Spacer(minLength: 0)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule().fill(configuration.isOn ? Theme.amber.color : .white.opacity(0.14))
                    Circle().fill(.white)
                        .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                        .padding(2)
                }
                .frame(width: 32, height: 19)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
