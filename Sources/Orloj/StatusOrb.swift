import AppKit

/// The menu bar "sky iris": a miniature of the dial's 24-hour sky ring, with the sun on it
/// and the current colour of the sky in the pupil.
enum StatusOrb {
    static func image(day: DayInfo, minute: Double, sunAlt: Double, dark: Bool, size: CGFloat = 16) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let c = CGPoint(x: rect.midX, y: rect.midY)
            let s = size / 16
            let rOut = 7.4 * s, rIn = 4.3 * s, rMid = (rOut + rIn) / 2
            // y-up: noon at the top, clockwise
            func angle(_ m: Double) -> CGFloat { CGFloat(-Double.pi / 2 - m / 1440 * 2 * .pi) }
            func pt(_ r: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)) }

            let n = 120
            for i in 0..<n {
                let m0 = Double(i) / Double(n) * 1440, m1 = Double(i + 1) / Double(n) * 1440
                let a0 = angle(m0), a1 = angle(m1) - 0.02
                ctx.beginPath()
                ctx.move(to: pt(rOut, a0))
                ctx.addArc(center: c, radius: rOut, startAngle: a0, endAngle: a1, clockwise: true)
                ctx.addLine(to: pt(rIn, a1))
                ctx.addArc(center: c, radius: rIn, startAngle: a1, endAngle: a0, clockwise: false)
                ctx.closePath()
                ctx.setFillColor(Sky.color(day.altitude(atMinute: (m0 + m1) / 2)).cgColor)
                ctx.fillPath()
            }
            ctx.setStrokeColor(dark ? CGColor(gray: 1, alpha: 0.35) : CGColor(gray: 0, alpha: 0.35))
            ctx.setLineWidth(0.5 * s)
            ctx.strokeEllipse(in: CGRect(x: c.x - rOut, y: c.y - rOut, width: rOut * 2, height: rOut * 2))

            // pupil: the sky right now
            let pr = 2.4 * s
            ctx.setFillColor(Sky.color(sunAlt).cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - pr, y: c.y - pr, width: pr * 2, height: pr * 2))

            // the sun
            let sp = pt(rMid, angle(minute))
            let sr = 2.1 * s
            let sunRect = CGRect(x: sp.x - sr, y: sp.y - sr, width: sr * 2, height: sr * 2)
            ctx.setFillColor(sunAlt > -0.833 ? CGColor(srgbRed: 1, green: 0.93, blue: 0.75, alpha: 1)
                                             : CGColor(gray: 0.05, alpha: 1))
            ctx.fillEllipse(in: sunRect)
            ctx.setStrokeColor(sunAlt > -0.833 ? CGColor(srgbRed: 0.55, green: 0.3, blue: 0.05, alpha: 0.9)
                                               : CGColor(srgbRed: 1, green: 0.8, blue: 0.5, alpha: 1))
            ctx.setLineWidth(0.7 * s)
            ctx.strokeEllipse(in: sunRect)
            return true
        }
        img.isTemplate = false
        return img
    }
}
