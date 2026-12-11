import Foundation
import CoreLocation
import AppKit

struct GeoLocation: Equatable {
    var lat: Double
    var lon: Double
    var name: String
    var precise: Bool
}

enum LocationStore {
    static func current() -> GeoLocation {
        let d = UserDefaults.standard
        if d.bool(forKey: Prefs.precise), d.object(forKey: "preciseLat") != nil {
            return GeoLocation(lat: d.double(forKey: "preciseLat"), lon: d.double(forKey: "preciseLon"),
                               name: d.string(forKey: "preciseName") ?? "Current location", precise: true)
        }
        return fromTimeZone(.current)
    }

    /// Without location permission, use the coordinates of the time zone's reference city.
    static func fromTimeZone(_ tz: TimeZone) -> GeoLocation {
        let id = tz.identifier
        let city = id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id
        if let c = zoneTab[id] { return GeoLocation(lat: c.0, lon: c.1, name: city, precise: false) }
        return GeoLocation(lat: 35, lon: Double(tz.secondsFromGMT()) / 240, name: city, precise: false)
    }

    static let zoneTab: [String: (Double, Double)] = {
        guard let text = try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8) else { return [:] }
        var out: [String: (Double, Double)] = [:]
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let cols = line.split(separator: "\t")
            guard cols.count >= 3, let c = parse(String(cols[1])) else { continue }
            out[String(cols[2])] = c
        }
        return out
    }()

    private static func parse(_ s: String) -> (Double, Double)? {
        let chars = Array(s)
        guard let split = chars.indices.dropFirst().first(where: { chars[$0] == "+" || chars[$0] == "-" }) else { return nil }
        func dms(_ part: ArraySlice<Character>, degDigits: Int) -> Double? {
            guard let sign = part.first else { return nil }
            let digits = String(part.dropFirst())
            guard digits.count >= degDigits + 2, let deg = Double(digits.prefix(degDigits)) else { return nil }
            let rest = digits.dropFirst(degDigits)
            let mins = Double(rest.prefix(2)) ?? 0
            let secs = rest.count >= 4 ? Double(rest.dropFirst(2).prefix(2)) ?? 0 : 0
            let v = deg + mins / 60 + secs / 3600
            return sign == "-" ? -v : v
        }
        guard let lat = dms(chars[..<split], degDigits: 2), let lon = dms(chars[split...], degDigits: 3) else { return nil }
        return (lat, lon)
    }
}

@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate {
    static let shared = LocationService()
    private let manager = CLLocationManager()
    var onUpdate: (() -> Void)?

    func enable() {
        UserDefaults.standard.set(true, forKey: Prefs.precise)
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: openPrivacySettings()
        default: manager.requestLocation()
        }
        onUpdate?()
    }

    func disable() {
        UserDefaults.standard.set(false, forKey: Prefs.precise)
        onUpdate?()
    }

    private func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        MainActor.assumeIsolated {
            let s = m.authorizationStatus
            if s != .notDetermined && s != .denied && s != .restricted { m.requestLocation() }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            guard let l = locations.last else { return }
            let d = UserDefaults.standard
            d.set(l.coordinate.latitude, forKey: "preciseLat")
            d.set(l.coordinate.longitude, forKey: "preciseLon")
            onUpdate?()
            CLGeocoder().reverseGeocodeLocation(l) { places, _ in
                guard let name = places?.first?.locality ?? places?.first?.name else { return }
                DispatchQueue.main.async {
                    UserDefaults.standard.set(name, forKey: "preciseName")
                    MainActor.assumeIsolated { LocationService.shared.onUpdate?() }
                }
            }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {}
}

