import Foundation

/// Weather from Open-Meteo (free, no API key). Coordinates are rounded to ~1 km before they leave the Mac.
struct WeatherReport {
    struct Hour { let time: Date; let temp: Double; let code: Int; let isDay: Bool }
    struct Day { let start: Date; let hi: Double; let lo: Double; let code: Int }

    let fetched: Date
    let lat: Double
    let lon: Double
    let current: Hour
    let hours: [Hour]
    let days: [Day]
}

/// What the panel shows for one moment: live conditions for "now", the hourly forecast while time travelling.
struct WeatherReading {
    let temp: Double?
    let code: Int
    let isDay: Bool
    let hi: Double?
    let lo: Double?
    let live: Bool

    var symbol: String { WMO.symbol(code, day: isDay) }
    var condition: String { WMO.name(code) }
}

extension WeatherReport {
    func reading(at date: Date, now: Date, calendar cal: Calendar) -> WeatherReading? {
        let day = days.first { cal.isDate($0.start.addingTimeInterval(6 * 3600), inSameDayAs: date) }
        // "Current" conditions only count as live while they're fresh; after that, fall back to the hourly forecast.
        if abs(date.timeIntervalSince(now)) < 45 * 60, now.timeIntervalSince(current.time) < 90 * 60 {
            return WeatherReading(temp: current.temp, code: current.code, isDay: current.isDay,
                                  hi: day?.hi, lo: day?.lo, live: true)
        }
        if let h = hours.min(by: { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }),
           abs(h.time.timeIntervalSince(date)) <= 45 * 60 {
            return WeatherReading(temp: h.temp, code: h.code, isDay: h.isDay, hi: day?.hi, lo: day?.lo, live: false)
        }
        if let day {
            return WeatherReading(temp: nil, code: day.code, isDay: true, hi: day.hi, lo: day.lo, live: false)
        }
        return nil
    }
}

enum WeatherClient {
    static let attributionURL = URL(string: "https://open-meteo.com/")!
    static let licenseURL = URL(string: "https://creativecommons.org/licenses/by/4.0/")!

    /// Ephemeral: nothing (including the coordinates in the URL) is cached to disk.
    private static let session = URLSession(configuration: .ephemeral)

    static var fahrenheit: Bool { Locale.autoupdatingCurrent.measurementSystem == .us }

    static func fetch(lat: Double, lon: Double) async throws -> WeatherReport {
        let la = (lat * 100).rounded() / 100, lo = (lon * 100).rounded() / 100
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(la)),
            .init(name: "longitude", value: String(lo)),
            .init(name: "current", value: "temperature_2m,weather_code,is_day"),
            .init(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min,weather_code"),
            .init(name: "timezone", value: "auto"),
            .init(name: "timeformat", value: "unixtime"),
            .init(name: "past_days", value: "1"),
            .init(name: "forecast_days", value: "8"),
            .init(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
        ]
        var req = URLRequest(url: c.url!, timeoutInterval: 15)
        req.setValue("Orloj", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let r = try JSONDecoder().decode(Raw.self, from: data)

        func at<T>(_ a: [T?], _ i: Int) -> T? { i < a.count ? a[i] : nil }
        var hours: [WeatherReport.Hour] = []
        for i in r.hourly.time.indices {
            guard let t = at(r.hourly.temperature_2m, i), let w = at(r.hourly.weather_code, i) else { continue }
            hours.append(.init(time: Date(timeIntervalSince1970: r.hourly.time[i]), temp: t, code: w,
                               isDay: at(r.hourly.is_day, i) != 0))
        }
        var days: [WeatherReport.Day] = []
        for i in r.daily.time.indices {
            guard let hi = at(r.daily.temperature_2m_max, i), let lo = at(r.daily.temperature_2m_min, i) else { continue }
            days.append(.init(start: Date(timeIntervalSince1970: r.daily.time[i]), hi: hi, lo: lo,
                              code: at(r.daily.weather_code, i) ?? 0))
        }
        let cur = WeatherReport.Hour(time: Date(timeIntervalSince1970: r.current.time), temp: r.current.temperature_2m,
                                     code: r.current.weather_code, isDay: r.current.is_day != 0)
        return WeatherReport(fetched: Date(), lat: lat, lon: lon, current: cur, hours: hours, days: days)
    }

    private struct Raw: Decodable {
        struct Current: Decodable { let time: Double; let temperature_2m: Double; let weather_code: Int; let is_day: Int }
        struct Hourly: Decodable { let time: [Double]; let temperature_2m: [Double?]; let weather_code: [Int?]; let is_day: [Int?] }
        struct Daily: Decodable { let time: [Double]; let temperature_2m_max: [Double?]; let temperature_2m_min: [Double?]; let weather_code: [Int?] }
        let current: Current
        let hourly: Hourly
        let daily: Daily
    }
}

/// WMO weather interpretation codes.
enum WMO {
    static func symbol(_ c: Int, day: Bool) -> String {
        switch c {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1: return day ? "sun.max.fill" : "moon.fill"
        case 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55: return "cloud.drizzle.fill"
        case 56, 57, 66, 67: return "cloud.sleet.fill"
        case 61, 63: return "cloud.rain.fill"
        case 65: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 80, 81, 82: return day ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func name(_ c: Int) -> String {
        switch c {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Cloudy"
        case 45, 48: return "Fog"
        case 51, 53, 55: return "Drizzle"
        case 56, 57: return "Freezing drizzle"
        case 61: return "Light rain"
        case 63: return "Rain"
        case 65: return "Heavy rain"
        case 66, 67: return "Freezing rain"
        case 71: return "Light snow"
        case 73: return "Snow"
        case 75: return "Heavy snow"
        case 77: return "Snow grains"
        case 80, 81, 82: return "Showers"
        case 85, 86: return "Snow showers"
        case 95: return "Thunderstorm"
        case 96, 99: return "Thunderstorm, hail"
        default: return "—"
        }
    }
}
