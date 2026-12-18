import Foundation

public struct Weather: Equatable, Codable {
    public let temperature: Double
    public let condition: String
    public let cityName: String
    public let hourlyForecast: [Double]

    public init(
        temperature: Double,
        condition: String,
        cityName: String,
        hourlyForecast: [Double]
    ) {
        self.temperature = temperature
        self.condition = condition
        self.cityName = cityName
        self.hourlyForecast = hourlyForecast
    }
}
