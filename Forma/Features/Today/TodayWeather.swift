import CoreLocation
import Foundation
import Observation
import SwiftUI

/// Training weather from Open-Meteo (free, no key, CC BY 4.0; attribution shown on the card), the same source the
/// web app uses. One glance (temperature + condition), three facts, one recommendation for today's sport.
struct TodayWeather: Sendable {
    struct Hour: Sendable {
        let time: String   // local "2026-11-19T18:00"
        let hour: Int
        let feels: Double
        let rain: Double
        let gust: Double
        let uv: Double
    }
    let temp: Double
    let feels: Double
    let wind: Double
    let gust: Double
    let code: Int
    let isDay: Bool
    let todayMax: Double
    let todayMin: Double
    let rainMax: Double
    let hours: [Hour]

    var best: Hour? {
        let candidates = hours.filter { $0.hour >= 6 && $0.hour <= 21 }
        return candidates.min { Self.penalty($0) < Self.penalty($1) }
    }

    private static func penalty(_ h: Hour) -> Double {
        abs(h.feels - 17) + h.rain * 0.25 + max(0, h.gust - 22) * 0.6 + max(0, h.uv - 6) * 2.5
    }

    enum Condition: String { case clear, partly, cloudy, fog, drizzle, rain, snow, storm }

    var condition: Condition {
        switch code {
        case 0: .clear
        case 1...2: .partly
        case 3: .cloudy
        case 45, 48: .fog
        case 51...57: .drizzle
        case 61...67, 80...82: .rain
        case 71...77, 85, 86: .snow
        default: .storm
        }
    }

    enum Tone { case good, caution, indoor }

    /// One recommendation from the next ~3 hours. Thresholds are product choices, not medical advice.
    func advice(for sport: TodaySport) -> (tone: Tone, text: String)? {
        if sport == .gym { return nil }
        let near = Array(hours.prefix(3))
        let f = max(feels, near.map(\.feels).max() ?? feels)
        let r = max(0, near.map(\.rain).max() ?? 0)
        let g = max(gust, near.map(\.gust).max() ?? gust)
        let wet = sport == .hoops ? String(localized: "The court is probably wet. Better indoors today.") : String(localized: "Rain likely. Treadmill, trainer, or move it later.")
        if sport == .ride && g >= 32 { return (.indoor, String(localized: "Strong wind. Consider an indoor ride today.")) }
        if r >= 60 { return (.indoor, wet) }
        if f >= 33 { return (.indoor, String(localized: "Very hot. Train indoors or wait for the evening.")) }
        if f >= 28 { return (.caution, String(localized: "Hot out. Go early or late, slow down, drink more.")) }
        if f <= 5 { return (.caution, String(localized: "Cold out. Warm up longer and layer up.")) }
        if sport == .ride && g >= 24 { return (.caution, String(localized: "Strong wind. Consider an indoor ride today.")) }
        if r >= 35 { return (.caution, wet) }
        return (.good, String(localized: "Great conditions to train outside."))
    }
}

private struct OpenMeteo: Decodable {
    struct Current: Decodable {
        let time: String
        let temperature_2m: Double
        let apparent_temperature: Double
        let wind_speed_10m: Double
        let wind_gusts_10m: Double
        let weather_code: Int
        let is_day: Int
    }
    struct Hourly: Decodable {
        let time: [String]
        let apparent_temperature: [Double?]
        let precipitation_probability: [Double?]
        let wind_gusts_10m: [Double?]
        let uv_index: [Double?]
    }
    struct Daily: Decodable {
        let temperature_2m_max: [Double?]
        let temperature_2m_min: [Double?]
        let precipitation_probability_max: [Double?]
    }
    let current: Current
    let hourly: Hourly
    let daily: Daily
}

/// One-shot "where am I" for the weather card (city-level accuracy, when-in-use permission).
final class TodayLocator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var completion: ((CLLocationCoordinate2D?) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func locate(_ done: @escaping (CLLocationCoordinate2D?) -> Void) {
        completion = done
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: finish(nil)
        default: manager.requestLocation()
        }
    }

    private func finish(_ c: CLLocationCoordinate2D?) {
        let done = completion
        completion = nil
        DispatchQueue.main.async { done?(c) }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard completion != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        case .denied, .restricted: finish(nil)
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(locations.last?.coordinate)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(nil)
    }
}

/// Saved location (default Tel Aviv, as the web) and a one-tap "use my location". Coordinates rounded to ~1 km.
@MainActor @Observable
final class TodayWeatherModel {
    static let shared = TodayWeatherModel()
    private(set) var weather: TodayWeather?
    private(set) var failed = false
    private(set) var locating = false
    private(set) var loadedAt: Date?
    private(set) var lat: Double
    private(set) var lon: Double
    private(set) var isDefault: Bool
    @ObservationIgnored private let locator = TodayLocator()

    init() {
        let d = UserDefaults.standard
        if d.object(forKey: "today.weather.lat") != nil {
            lat = d.double(forKey: "today.weather.lat")
            lon = d.double(forKey: "today.weather.lon")
            isDefault = false
        } else {
            lat = 32.09
            lon = 34.78
            isDefault = true
        }
    }

    func load(force: Bool = false) async {
        if Config.demo { failed = true; return }
        if !force, let l = loadedAt, Date().timeIntervalSince(l) < 30 * 60, weather != nil { return }
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        c?.queryItems = [
            URLQueryItem(name: "latitude", value: String(lat)),
            URLQueryItem(name: "longitude", value: String(lon)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,wind_speed_10m,wind_gusts_10m,weather_code,is_day"),
            URLQueryItem(name: "hourly", value: "apparent_temperature,precipitation_probability,wind_gusts_10m,uv_index"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "wind_speed_unit", value: "kmh"),
        ]
        guard let url = c?.url else { failed = true; return }
        do {
            let (data, res) = try await URLSession.shared.data(from: url)
            guard (res as? HTTPURLResponse)?.statusCode == 200 else { failed = weather == nil; return }
            let j = try JSONDecoder().decode(OpenMeteo.self, from: data)
            weather = Self.parse(j)
            failed = false
            loadedAt = Date()
        } catch {
            failed = weather == nil
        }
    }

    private static func parse(_ j: OpenMeteo) -> TodayWeather {
        let nowHour = Int(j.current.time.dropFirst(11).prefix(2)) ?? 0
        var hours: [TodayWeather.Hour] = []
        for (i, t) in j.hourly.time.enumerated() {
            let h = Int(t.dropFirst(11).prefix(2)) ?? 0
            guard h >= nowHour else { continue }
            hours.append(TodayWeather.Hour(time: t, hour: h,
                                           feels: value(j.hourly.apparent_temperature, i),
                                           rain: value(j.hourly.precipitation_probability, i),
                                           gust: value(j.hourly.wind_gusts_10m, i),
                                           uv: value(j.hourly.uv_index, i)))
        }
        let cur = j.current
        return TodayWeather(temp: cur.temperature_2m, feels: cur.apparent_temperature, wind: cur.wind_speed_10m,
                            gust: cur.wind_gusts_10m, code: cur.weather_code, isDay: cur.is_day == 1,
                            todayMax: (j.daily.temperature_2m_max.first ?? nil) ?? cur.temperature_2m,
                            todayMin: (j.daily.temperature_2m_min.first ?? nil) ?? cur.temperature_2m,
                            rainMax: (j.daily.precipitation_probability_max.first ?? nil) ?? 0,
                            hours: hours)
    }

    private static func value(_ a: [Double?], _ i: Int) -> Double { i < a.count ? (a[i] ?? 0) : 0 }

    func locateMe() {
        guard !locating else { return }
        locating = true
        locator.locate { [weak self] coord in
            Task { @MainActor in
                guard let self else { return }
                self.locating = false
                guard let coord else { return }
                self.lat = (coord.latitude * 100).rounded() / 100
                self.lon = (coord.longitude * 100).rounded() / 100
                self.isDefault = false
                UserDefaults.standard.set(self.lat, forKey: "today.weather.lat")
                UserDefaults.standard.set(self.lon, forKey: "today.weather.lon")
                await self.load(force: true)
            }
        }
    }
}

struct TodayWeatherCard: View {
    let sport: TodaySport?
    @State private var model = TodayWeatherModel.shared

    var body: some View {
        Group {
            if let w = model.weather {
                content(w)
            } else if model.failed {
                Card { Text("Weather is unavailable right now.").font(.subheadline).foregroundStyle(.secondary) }
            } else {
                Card { ProgressView().frame(maxWidth: .infinity, minHeight: 90) }
            }
        }
        .task { await model.load() }
    }

    private func symbol(_ w: TodayWeather) -> String {
        switch w.condition {
        case .clear: w.isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partly: w.isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .storm: "cloud.bolt.rain.fill"
        }
    }

    private func conditionLabel(_ c: TodayWeather.Condition) -> String {
        switch c {
        case .clear: String(localized: "Clear")
        case .partly: String(localized: "Partly cloudy")
        case .cloudy: String(localized: "Cloudy")
        case .fog: String(localized: "Fog")
        case .drizzle: String(localized: "Drizzle")
        case .rain: String(localized: "Rain")
        case .snow: String(localized: "Snow")
        case .storm: String(localized: "Storm")
        }
    }

    @ViewBuilder private func content(_ w: TodayWeather) -> some View {
        let r = { (v: Double) in Int(v.rounded()) }
        Card {
            HStack(alignment: .top) {
                Image(systemName: symbol(w)).symbolRenderingMode(.multicolor).font(.system(size: 36))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(r(w.temp))°").font(.system(size: 34, weight: .semibold).monospacedDigit())
                    Text("\(conditionLabel(w.condition)) · \(r(w.todayMax))° / \(r(w.todayMin))°").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    model.locateMe()
                } label: {
                    Label(model.locating ? "Locating…" : model.isDefault ? "Tel Aviv" : "Your location", systemImage: "location.fill")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
            HStack(spacing: 14) {
                Text("Feels \(r(w.feels))°")
                Label(w.gust - w.wind >= 10 ? "Wind \(r(w.wind)) km/h · gusts \(r(w.gust))" : "Wind \(r(w.wind)) km/h", systemImage: "wind")
                Label("Rain \(r(w.rainMax))%", systemImage: "drop.fill")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if let sport, let a = w.advice(for: sport) {
                Label(a.text, systemImage: a.tone == .good ? "hand.thumbsup.fill" : a.tone == .caution ? "exclamationmark.triangle.fill" : "house.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(a.tone == .good ? Theme.ok : a.tone == .caution ? Theme.waiting : Theme.strength)
            }
            Divider()
            HStack {
                if let best = w.best, sport != .gym {
                    Text("Best time outside: \(String(best.time.dropFirst(11).prefix(5)))")
                }
                Spacer()
                Link("Weather: Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}
