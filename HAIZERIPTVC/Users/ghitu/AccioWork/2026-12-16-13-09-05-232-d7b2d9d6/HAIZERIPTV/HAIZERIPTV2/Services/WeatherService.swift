import Foundation

/// Météo réelle pour la carte d'accueil (Open-Meteo, sans clé).
struct WeatherNow: Equatable {
    var city: String
    var temperature: Int
    var label: String
    var symbol: String
    var wind: Int
    var humidity: Int
}

enum WeatherService {

    private struct Payload: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let relative_humidity_2m: Int
            let weather_code: Int
            let wind_speed_10m: Double
        }
        let current: Current
    }

    /// Paris par défaut ; la ville est réglable plus tard dans les Réglages.
    static func load(city: String = "Paris") async -> WeatherNow? {
        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=48.8566&longitude=2.3522"
            + "&current=temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m&timezone=Europe%2FParis"
        guard let url = URL(string: urlString) else { return nil }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        let code = payload.current.weather_code
        return WeatherNow(
            city: city,
            temperature: Int(payload.current.temperature_2m.rounded()),
            label: label(for: code),
            symbol: symbol(for: code),
            wind: Int(payload.current.wind_speed_10m.rounded()),
            humidity: payload.current.relative_humidity_2m
        )
    }

    private static func label(for code: Int) -> String {
        switch code {
        case 0: return "Ciel dégagé"
        case 1: return "Plutôt dégagé"
        case 2: return "Partiellement nuageux"
        case 3: return "Couvert"
        case 45, 48: return "Brouillard"
        case 51, 53, 55, 56, 57: return "Bruine"
        case 61, 63, 65, 66, 67: return "Pluie"
        case 71, 73, 75, 77: return "Neige"
        case 80, 81, 82: return "Averses"
        case 85, 86: return "Averses de neige"
        case 95, 96, 99: return "Orage"
        default: return "Météo"
        }
    }

    private static func symbol(for code: Int) -> String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "snowflake"
        case 80, 81, 82: return "cloud.heavyrain.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}
