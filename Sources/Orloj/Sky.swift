import SwiftUI
import AppKit

struct RGB {
    var r, g, b: Double

    static func hex(_ v: UInt32) -> RGB {
        RGB(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    func mix(_ o: RGB, _ t: Double) -> RGB {
        RGB(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t)
    }

    func lifted(_ t: Double) -> RGB { mix(RGB(r: 1, g: 1, b: 1), t) }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
    var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
}

enum Theme {
    static let amber = RGB.hex(0xF6B062)
    static let moonLit = RGB.hex(0xF1E9D6)
    static let ink = RGB.hex(0x07080E)
}

/// The colour of the sky as a function of solar altitude.
enum Sky {
    static let stops: [(Double, RGB)] = [
        (-90, .hex(0x020309)),
        (-18, .hex(0x060A1C)),
        (-12, .hex(0x0D1536)),
        (-8, .hex(0x1B2862)),
        (-5, .hex(0x34408F)),
        (-2.5, .hex(0x7A4F9E)),
        (-0.8, .hex(0xD4697D)),
        (1, .hex(0xF08B5B)),
        (4, .hex(0xF7AF63)),
        (8, .hex(0xF6D293)),
        (14, .hex(0xA8D2EE)),
        (30, .hex(0x6AB3EC)),
        (60, .hex(0x3F91E1)),
        (90, .hex(0x2E7ED6)),
    ]

    static func color(_ alt: Double) -> RGB {
        if alt <= stops[0].0 { return stops[0].1 }
        for i in 1..<stops.count where alt <= stops[i].0 {
            let (a0, c0) = stops[i - 1], (a1, c1) = stops[i]
            var t = (alt - a0) / (a1 - a0)
            t = t * t * (3 - 2 * t)
            return c0.mix(c1, t)
        }
        return stops[stops.count - 1].1
    }

    static func phase(_ alt: Double) -> String {
        if alt >= 6 { return "Daylight" }
        if alt >= -0.833 { return "Golden hour" }
        if alt >= -6 { return "Blue hour" }
        if alt >= -12 { return "Nautical twilight" }
        if alt >= -18 { return "Astronomical twilight" }
        return "Night"
    }

    /// 0 in daylight → 1 in full darkness (drives the star field).
    static func darkness(_ alt: Double) -> Double { max(0, min(1, (-alt - 3) / 12)) }
}
