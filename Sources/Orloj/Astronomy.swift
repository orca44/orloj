import Foundation

/// Low-precision solar and lunar astronomy (NOAA / Meeus), good to about a minute for the sun.
enum Astro {
    static let rad = Double.pi / 180

    static func julianDay(_ d: Date) -> Double { d.timeIntervalSince1970 / 86400 + 2440587.5 }

    struct SolarParams {
        let declination: Double // radians
        let eqTime: Double      // minutes
    }

    static func solarParams(_ d: Date) -> SolarParams {
        let T = (julianDay(d) - 2451545) / 36525
        var L0 = fmod(280.46646 + T * (36000.76983 + T * 0.0003032), 360)
        if L0 < 0 { L0 += 360 }
        let M = 357.52911 + T * (35999.05029 - 0.0001537 * T)
        let e = 0.016708634 - T * (0.000042037 + 0.0000001267 * T)
        let Mr = M * rad
        let C = sin(Mr) * (1.914602 - T * (0.004817 + 0.000014 * T))
            + sin(2 * Mr) * (0.019993 - 0.000101 * T)
            + sin(3 * Mr) * 0.000289
        let omega = (125.04 - 1934.136 * T) * rad
        let lambda = (L0 + C - 0.00569 - 0.00478 * sin(omega)) * rad
        let eps0 = 23 + (26 + (21.448 - T * (46.815 + T * (0.00059 - T * 0.001813))) / 60) / 60
        let eps = (eps0 + 0.00256 * cos(omega)) * rad
        let decl = asin(sin(eps) * sin(lambda))
        var y = tan(eps / 2); y *= y
        let L0r = L0 * rad
        let eq = y * sin(2 * L0r) - 2 * e * sin(Mr) + 4 * e * y * sin(Mr) * cos(2 * L0r)
            - 0.5 * y * y * sin(4 * L0r) - 1.25 * e * e * sin(2 * Mr)
        return SolarParams(declination: decl, eqTime: 4 * eq / rad)
    }

    /// Geometric sun altitude in degrees.
    static func sunAltitude(_ d: Date, lat: Double, lon: Double, params: SolarParams? = nil) -> Double {
        let p = params ?? solarParams(d)
        let utcMinutes = d.timeIntervalSince1970 / 60
        let tst = utcMinutes + p.eqTime + 4 * lon
        let ha = (tst / 4 - 180) * rad
        let latr = lat * rad
        let cosZ = sin(latr) * sin(p.declination) + cos(latr) * cos(p.declination) * cos(ha)
        return 90 - acos(max(-1, min(1, cosZ))) / rad
    }

    static func daylightHours(noon: Date, lat: Double) -> Double {
        let p = solarParams(noon)
        let phi = lat * rad
        let c = (sin(-0.833 * rad) - sin(phi) * sin(p.declination)) / (cos(phi) * cos(p.declination))
        if c >= 1 { return 0 }
        if c <= -1 { return 24 }
        return 2 * acos(c) / rad / 15
    }

    static func dayInfo(start: Date, lat: Double, lon: Double) -> DayInfo {
        let params = solarParams(start.addingTimeInterval(12 * 3600))
        var a = [Double](repeating: 0, count: 1441)
        for i in 0...1440 {
            a[i] = sunAltitude(start.addingTimeInterval(Double(i) * 60), lat: lat, lon: lon, params: params)
        }
        func rising(_ h: Double) -> Date? {
            for i in 0..<1440 where a[i] < h && a[i + 1] >= h {
                let f = (h - a[i]) / (a[i + 1] - a[i])
                return start.addingTimeInterval((Double(i) + f) * 60)
            }
            return nil
        }
        func setting(_ h: Double) -> Date? {
            for i in (0..<1440).reversed() where a[i] >= h && a[i + 1] < h {
                let f = (a[i] - h) / (a[i] - a[i + 1])
                return start.addingTimeInterval((Double(i) + f) * 60)
            }
            return nil
        }
        var maxI = 0
        for i in 1...1440 where a[i] > a[maxI] { maxI = i }
        let sunrise = rising(-0.833), sunset = setting(-0.833)
        let daylight: TimeInterval
        if let r = sunrise, let s = sunset, s > r {
            daylight = s.timeIntervalSince(r)
        } else {
            daylight = Double(a.dropLast().filter { $0 >= -0.833 }.count) * 60
        }
        return DayInfo(
            start: start, altitudes: a,
            sunrise: sunrise, sunset: sunset,
            civilDawn: rising(-6), civilDusk: setting(-6),
            goldenEnd: rising(6), goldenStart: setting(6),
            solarNoon: start.addingTimeInterval(Double(maxI) * 60),
            maxAltitude: a[maxI], daylight: daylight)
    }

    static func moon(_ d: Date) -> MoonInfo {
        let T = (julianDay(d) - 2451545) / 36525
        let D = 297.8501921 + 445267.1114034 * T
        let M = 357.5291092 + 35999.0502909 * T
        let Mp = 134.9633964 + 477198.8675055 * T
        var E = D + 6.289 * sin(Mp * rad) - 2.100 * sin(M * rad) + 1.274 * sin((2 * D - Mp) * rad)
            + 0.658 * sin(2 * D * rad) + 0.214 * sin(2 * Mp * rad) + 0.110 * sin(D * rad)
        E = fmod(E, 360); if E < 0 { E += 360 }
        return MoonInfo(phase: E / 360, illumination: (1 - cos(E * rad)) / 2)
    }
}

struct DayInfo {
    let start: Date
    let altitudes: [Double]
    let sunrise, sunset, civilDawn, civilDusk, goldenEnd, goldenStart: Date?
    let solarNoon: Date
    let maxAltitude: Double
    let daylight: TimeInterval

    func altitude(atMinute m: Double) -> Double {
        let x = max(0, min(1440, m))
        let i = min(1439, Int(x))
        let f = x - Double(i)
        return altitudes[i] * (1 - f) + altitudes[i + 1] * f
    }

    var events: [(String, Date)] {
        var e: [(String, Date?)] = [
            ("First light", civilDawn), ("Sunrise", sunrise), ("Solar noon", solarNoon),
            ("Golden hour", goldenStart), ("Sunset", sunset), ("Last light", civilDusk),
        ]
        e.sort { ($0.1 ?? .distantFuture) < ($1.1 ?? .distantFuture) }
        return e.compactMap { n, d in d.map { (n, $0) } }
    }
}

struct MoonInfo {
    let phase: Double        // 0 new → 0.5 full → 1 new
    let illumination: Double // 0…1

    var name: String {
        switch phase {
        case ..<0.0339, 0.9661...: return "New moon"
        case ..<0.216: return "Waxing crescent"
        case ..<0.284: return "First quarter"
        case ..<0.466: return "Waxing gibbous"
        case ..<0.534: return "Full moon"
        case ..<0.716: return "Waning gibbous"
        case ..<0.784: return "Last quarter"
        default: return "Waning crescent"
        }
    }
}

struct YearCurve {
    let start: Date
    let hours: [Double]
    let minH, maxH: Double
    let minIdx, maxIdx: Int

    func fraction(_ i: Int) -> Double {
        let span = maxH - minH
        guard span > 0.05 else { return 0.5 }
        return (hours[max(0, min(hours.count - 1, i))] - minH) / span
    }
}
