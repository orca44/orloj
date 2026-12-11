import SwiftUI

/// Everything the dial needs for one frame.
struct DialState {
    var shown: Date
    var minute: Double      // minutes since local midnight of `shown`
    var seconds: Double     // fractional seconds
    var day: DayInfo
    var year: YearCurve
    var yearIndex: Int
    var todayIndex: Int?    // real today (when travelling within the same year)
    var moon: MoonInfo
    var sunAlt: Double
    var south: Bool
    var hoverMinute: Double?
    var use24h: Bool
    var minimal = false     // app icon rendering
}

enum DialGeo {
    /// Noon at the top, midnight at the bottom, time running clockwise (y-down coordinates).
    static func angle(minute m: Double) -> Double { .pi / 2 + m / 1440 * 2 * .pi }

    static func minute(angle a: Double) -> Double {
        var f = (a - .pi / 2) / (2 * .pi)
        f -= floor(f)
        return f * 1440
    }

    static func yearAngle(_ i: Int, of n: Int) -> Double { -.pi / 2 + Double(i) / Double(n) * 2 * .pi }
}

extension CGRect {
    init(center c: CGPoint, radius r: CGFloat) { self.init(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r) }
}

struct DialFace: View {
    let state: DialState
    var body: some View {
        ZStack {
            StaticDial(state: state).equatable()
            Canvas { ctx, size in DialPainter.drawDynamic(&ctx, size: size, s: state) }
        }
    }
}

/// The slow-changing part of the dial (rings, numerals, year band). Only redrawn when its inputs change.
struct StaticDial: View, Equatable {
    let state: DialState

    static func == (a: StaticDial, b: StaticDial) -> Bool {
        let x = a.state, y = b.state
        return x.day.start == y.day.start && x.year.start == y.year.start && x.yearIndex == y.yearIndex
            && x.todayIndex == y.todayIndex && x.use24h == y.use24h && x.minimal == y.minimal
            && Int(x.minute / 2) == Int(y.minute / 2) && Int(x.sunAlt * 2) == Int(y.sunAlt * 2)
            && x.year.hours.count == y.year.hours.count && x.day.altitudes[720] == y.day.altitudes[720]
    }

    var body: some View {
        Canvas { ctx, size in DialPainter.drawStatic(&ctx, size: size, s: state) }
    }
}

enum DialPainter {
    static func drawStatic(_ ctx: inout GraphicsContext, size: CGSize, s: DialState) {
        let R = min(size.width, size.height) / 2
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        func pt(_ r: CGFloat, _ a: Double) -> CGPoint { CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a))) }
        func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(center: c, radius: r)) }
        func arc(_ r: CGFloat, _ a0: Double, _ a1: Double) -> Path {
            var p = Path()
            let steps = max(2, Int(abs(a1 - a0) / 0.03))
            p.addLines((0...steps).map { pt(r, a0 + (a1 - a0) * Double($0) / Double(steps)) })
            return p
        }
        func line(_ a: Double, _ r0: CGFloat, _ r1: CGFloat) -> Path {
            var p = Path(); p.move(to: pt(r0, a)); p.addLine(to: pt(r1, a)); return p
        }
        func glow(_ p: CGPoint, _ r: CGFloat, _ color: Color) {
            ctx.fill(Path(ellipseIn: CGRect(center: p, radius: r)),
                     with: .radialGradient(Gradient(stops: [.init(color: color, location: 0), .init(color: color.opacity(0.35), location: 0.35),
                                                            .init(color: color.opacity(0), location: 1)]),
                                           center: p, startRadius: 0, endRadius: r))
        }

        let skyNow = Sky.color(s.sunAlt)
        let amber = Theme.amber.color
        let ringMid = R * 0.775, ringW = R * 0.17
        let ringIn = ringMid - ringW / 2, ringOut = ringMid + ringW / 2
        let sunA = DialGeo.angle(minute: s.minute)
        let rb = R * 0.465, rt = R * 0.6

        // Body of the instrument
        let body = circle(R * 0.995)
        ctx.fill(body, with: .radialGradient(
            Gradient(colors: [skyNow.color.opacity(0.20), Color(white: 0.03).opacity(0.92)]),
            center: c, startRadius: 0, endRadius: R))
        ctx.stroke(body, with: .color(.white.opacity(0.08)), lineWidth: 1)

        // Hour ticks and numerals
        for h in 0..<24 {
            let a = DialGeo.angle(minute: Double(h) * 60)
            let major = h % 6 == 0
            let labelled = h % 3 == 0
            ctx.stroke(line(a, ringOut + R * 0.02, ringOut + R * (major ? 0.055 : labelled ? 0.045 : 0.035)),
                       with: .color(.white.opacity(major ? 0.5 : labelled ? 0.3 : 0.18)), lineWidth: major ? 1.3 : 1)
            guard !s.minimal, labelled else { continue }
            var diff = abs(DialGeo.minute(angle: a) - s.minute)
            diff = min(diff, 1440 - diff)
            let near = max(0, 1 - diff / 90)
            let label: String
            if s.use24h { label = String(format: "%02d", h) } else { label = "\(h % 12 == 0 ? 12 : h % 12)" }
            let t = Text(label)
                .font(.system(size: R * (major ? 0.066 : 0.058), weight: major ? .semibold : .medium))
                .monospacedDigit()
                .foregroundColor(near > 0 ? Theme.amber.lifted(0.4).color.opacity(0.55 + 0.45 * near)
                                          : .white.opacity(major ? 0.72 : 0.45))
            ctx.draw(t, at: pt(R * 0.935, a), anchor: .center)
        }

        // The sky ring: every minute of the day, coloured by where the sun actually is.
        var stops: [Gradient.Stop] = []
        for m in stride(from: 0, through: 1440, by: 5) {
            stops.append(.init(color: Sky.color(s.day.altitude(atMinute: Double(m))).color, location: Double(m) / 1440))
        }
        let ring = circle(ringMid)
        ctx.stroke(ring, with: .conicGradient(Gradient(stops: stops), center: c, angle: .radians(.pi / 2)), lineWidth: ringW)
        ctx.stroke(ring, with: .radialGradient(
            Gradient(stops: [.init(color: .black.opacity(0.45), location: 0), .init(color: .clear, location: 0.35),
                             .init(color: .clear, location: 0.7), .init(color: .black.opacity(0.3), location: 1)]),
            center: c, startRadius: ringIn, endRadius: ringOut), lineWidth: ringW)
        ctx.stroke(circle(ringIn), with: .color(.white.opacity(0.10)), lineWidth: 0.75)
        ctx.stroke(circle(ringOut), with: .color(.white.opacity(0.14)), lineWidth: 0.75)

        // Horizon crossings & solar noon
        for d in [s.day.sunrise, s.day.sunset].compactMap({ $0 }) {
            let a = DialGeo.angle(minute: d.timeIntervalSince(s.day.start) / 60)
            ctx.stroke(line(a, ringIn - R * 0.03, ringIn + R * 0.045), with: .color(.white.opacity(0.85)), lineWidth: 1.3)
        }
        let noonA = DialGeo.angle(minute: s.day.solarNoon.timeIntervalSince(s.day.start) / 60)
        ctx.fill(Path(ellipseIn: CGRect(center: pt(ringIn - R * 0.025, noonA), radius: R * 0.009)), with: .color(amber.opacity(0.9)))

        // Year band: the length of every day of the year, today glowing on it.
        let n = s.year.hours.count
        var curve = Path()
        curve.addLines((0..<n).map { i in
            pt(rb + R * 0.02 + (rt - rb - R * 0.02) * CGFloat(s.year.fraction(i)), DialGeo.yearAngle(i, of: n))
        })
        curve.closeSubpath()
        var band = curve
        band.addPath(circle(rb))
        ctx.fill(band, with: .radialGradient(Gradient(colors: [Theme.amber.color.opacity(0.02), Theme.amber.color.opacity(0.16)]),
                                             center: c, startRadius: rb, endRadius: rt), style: FillStyle(eoFill: true))
        ctx.stroke(curve, with: .color(amber.opacity(0.38)), lineWidth: 0.9)
        ctx.stroke(circle(rb), with: .color(.white.opacity(0.06)), lineWidth: 0.75)
        let cal = Calendar.autoupdatingCurrent
        for m in 0..<12 {
            guard let ms = cal.date(byAdding: .month, value: m, to: s.year.start) else { continue }
            let i = (cal.ordinality(of: .day, in: .year, for: ms) ?? 1) - 1
            let a = DialGeo.yearAngle(i, of: n)
            ctx.stroke(line(a, rb - R * 0.018, rb), with: .color(.white.opacity(m % 3 == 0 ? 0.3 : 0.12)), lineWidth: 1)
        }
        func yearPoint(_ i: Int) -> CGPoint {
            pt(rb + R * 0.02 + (rt - rb - R * 0.02) * CGFloat(s.year.fraction(i)), DialGeo.yearAngle(i, of: n))
        }
        if let ti = s.todayIndex, ti != s.yearIndex {
            ctx.stroke(Path(ellipseIn: CGRect(center: yearPoint(ti), radius: R * 0.018)), with: .color(.white.opacity(0.45)), lineWidth: 1)
        }
        let ya = DialGeo.yearAngle(s.yearIndex, of: n)
        let yp = yearPoint(s.yearIndex)
        ctx.stroke(line(ya, rb, hypot(yp.x - c.x, yp.y - c.y)), with: .color(amber.opacity(0.35)), lineWidth: 1)
        glow(yp, R * 0.045, amber.opacity(0.7))
        ctx.fill(Path(ellipseIn: CGRect(center: yp, radius: R * 0.013)), with: .color(Theme.amber.lifted(0.5).color))
    }

    static func drawDynamic(_ ctx: inout GraphicsContext, size: CGSize, s: DialState) {
        let R = min(size.width, size.height) / 2
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        func pt(_ r: CGFloat, _ a: Double) -> CGPoint { CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a))) }
        func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(center: c, radius: r)) }
        func arc(_ r: CGFloat, _ a0: Double, _ a1: Double) -> Path {
            var p = Path()
            let steps = max(2, Int(abs(a1 - a0) / 0.03))
            p.addLines((0...steps).map { pt(r, a0 + (a1 - a0) * Double($0) / Double(steps)) })
            return p
        }
        func line(_ a: Double, _ r0: CGFloat, _ r1: CGFloat) -> Path {
            var p = Path(); p.move(to: pt(r0, a)); p.addLine(to: pt(r1, a)); return p
        }
        func glow(_ p: CGPoint, _ r: CGFloat, _ color: Color) {
            ctx.fill(Path(ellipseIn: CGRect(center: p, radius: r)),
                     with: .radialGradient(Gradient(stops: [.init(color: color, location: 0), .init(color: color.opacity(0.35), location: 0.35),
                                                            .init(color: color.opacity(0), location: 1)]),
                                           center: p, startRadius: 0, endRadius: r))
        }

        let skyNow = Sky.color(s.sunAlt)
        let amber = Theme.amber.color
        let ringMid = R * 0.775, ringW = R * 0.17
        let ringIn = ringMid - ringW / 2, ringOut = ringMid + ringW / 2
        let sunA = DialGeo.angle(minute: s.minute)
        let rb = R * 0.465, rt = R * 0.6

        // Hover ghost
        if let hm = s.hoverMinute {
            let a = DialGeo.angle(minute: hm)
            ctx.stroke(line(a, ringIn - R * 0.02, ringOut + R * 0.02), with: .color(.white.opacity(0.9)), lineWidth: 1.5)
            ctx.stroke(Path(ellipseIn: CGRect(center: pt(ringMid, a), radius: R * 0.045)), with: .color(.white.opacity(0.6)), lineWidth: 1)
        }


        // Seconds comet
        if !s.minimal {
            let rs = R * 0.645
            ctx.stroke(circle(rs), with: .color(.white.opacity(0.04)), lineWidth: 1)
            let sa = -Double.pi / 2 + s.seconds / 60 * 2 * .pi
            let trail = 0.9
            let segs = 28
            for k in 0..<segs {
                let t0 = Double(k) / Double(segs), t1 = Double(k + 1) / Double(segs)
                ctx.stroke(arc(rs, sa - trail * (1 - t0), sa - trail * (1 - t1)),
                           with: .color(skyNow.lifted(0.6).color.opacity(t1 * t1 * 0.5)),
                           style: StrokeStyle(lineWidth: 0.6 + 1.2 * t1, lineCap: .round))
            }
            let head = pt(rs, sa)
            glow(head, R * 0.028, .white.opacity(0.45))
            ctx.fill(Path(ellipseIn: CGRect(center: head, radius: R * 0.008)), with: .color(.white.opacity(0.9)))
        }

        // The hand: a filament of gold from the year band to the sun
        ctx.stroke(line(sunA, rt + R * 0.015, ringIn - R * 0.005),
                   with: .linearGradient(Gradient(colors: [amber.opacity(0), amber.opacity(0.85)]),
                                         startPoint: pt(rt, sunA), endPoint: pt(ringIn, sunA)), lineWidth: 1.4)

        // Moon: placed where the sun would be when it stands at the moon's current height in the sky.
        let moonMinute = s.minute - s.moon.phase * 1440 * 1.0
        let ma = DialGeo.angle(minute: moonMinute)
        let mc = pt(ringMid, ma), mr = R * 0.05
        glow(mc, mr * 2.2, Theme.moonLit.color.opacity(0.15 + 0.3 * s.moon.illumination))
        ctx.fill(Path(ellipseIn: CGRect(center: mc, radius: mr)), with: .color(Color(white: 0.13)))
        ctx.fill(MoonShape.path(center: mc, r: mr, phase: s.moon.phase, south: s.south), with: .color(Theme.moonLit.color))
        ctx.stroke(Path(ellipseIn: CGRect(center: mc, radius: mr)), with: .color(.white.opacity(0.25)), lineWidth: 0.6)

        // Sun
        let sc = pt(ringMid, sunA)
        let up = s.sunAlt > -0.833
        let glowR = R * (up ? 0.2 : 0.11)
        glow(sc, glowR, Color(red: 1, green: 0.8, blue: 0.45).opacity(up ? 0.85 : 0.35))
        let sr = R * 0.062
        if up {
            ctx.fill(Path(ellipseIn: CGRect(center: sc, radius: sr)), with: .radialGradient(
                Gradient(colors: [.white, Color(red: 1, green: 0.86, blue: 0.55), Color(red: 0.98, green: 0.62, blue: 0.27)]),
                center: CGPoint(x: sc.x - sr * 0.3, y: sc.y - sr * 0.3), startRadius: 0, endRadius: sr * 1.3))
        } else {
            // Below the horizon the sun is drawn as an eclipse: a dark disc with a burning rim.
            ctx.fill(Path(ellipseIn: CGRect(center: sc, radius: sr)), with: .color(Color(white: 0.04)))
            ctx.stroke(Path(ellipseIn: CGRect(center: sc, radius: sr)), with: .color(Color(red: 1, green: 0.78, blue: 0.45)), lineWidth: 1.6)
        }
    }
}

enum MoonShape {
    static func path(center c: CGPoint, r: CGFloat, phase: Double, south: Bool) -> Path {
        var p = Path()
        let steps = 40
        var side: CGFloat = phase < 0.5 ? 1 : -1
        if south { side = -side }
        let e = CGFloat(cos(2 * .pi * phase))
        var pts: [CGPoint] = []
        for i in 0...steps {
            let a = -Double.pi / 2 + .pi * Double(i) / Double(steps)
            pts.append(CGPoint(x: c.x + side * r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a))))
        }
        for i in 0...steps {
            let a = Double.pi / 2 - .pi * Double(i) / Double(steps)
            pts.append(CGPoint(x: c.x + side * e * r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a))))
        }
        p.addLines(pts)
        p.closeSubpath()
        return p
    }
}

/// The interactive dial: drag the sun around to travel through the day, tap the centre to come back.
struct DialView: View {
    @ObservedObject var model: ClockModel
    let state: DialState
    let size: CGFloat

    var body: some View {
        let R = size / 2
        ZStack {
            DialFace(state: state)
            center(R: R)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let r0 = hypot(v.startLocation.x - R, v.startLocation.y - R)
                    guard r0 > R * 0.45 else { return }
                    model.hoverMinute = nil
                    model.scrub(toMinute: DialGeo.minute(angle: Double(atan2(v.location.y - R, v.location.x - R))))
                }
                .onEnded { v in
                    let r0 = hypot(v.startLocation.x - R, v.startLocation.y - R)
                    if r0 <= R * 0.45, hypot(v.translation.width, v.translation.height) < 4, model.isTravelling {
                        model.returnToNow()
                    }
                }
        )
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                let r = hypot(p.x - R, p.y - R) / R
                model.hoverMinute = (r > 0.66 && r < 0.9) ? DialGeo.minute(angle: Double(atan2(p.y - R, p.x - R))) : nil
            case .ended:
                model.hoverMinute = nil
            }
        }
    }

    @ViewBuilder
    private func center(R: CGFloat) -> some View {
        let hoverDate = state.hoverMinute.map { state.day.start.addingTimeInterval($0 * 60) }
        let (t, ap) = Fmt.clock(hoverDate ?? state.shown, h24: state.use24h)
        let line: String = {
            if let hm = state.hoverMinute { return Sky.phase(state.day.altitude(atMinute: hm)).uppercased() }
            return Fmt.template("EEEEMMMd").string(from: state.shown).uppercased()
        }()
        let lineColor: Color = state.hoverMinute.map { Sky.color(state.day.altitude(atMinute: $0)).lifted(0.45).color }
            ?? .white.opacity(0.55)
        VStack(spacing: R * 0.02) {
            if model.isTravelling && state.hoverMinute == nil {
                Text(Fmt.travel(model.targetOffset))
                    .font(.system(size: R * 0.062, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Theme.amber.color))
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(t).font(.system(size: R * 0.29, weight: .thin)).monospacedDigit().tracking(-1)
                if let ap { Text(ap).font(.system(size: R * 0.075, weight: .medium)).foregroundStyle(.white.opacity(0.55)) }
            }
            .foregroundStyle(.white)
            Text(line)
                .font(.system(size: R * 0.062, weight: .semibold))
                .tracking(1.3)
                .foregroundStyle(lineColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: R * 0.85)
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.15), value: model.isTravelling)
    }
}
