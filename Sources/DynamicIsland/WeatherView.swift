import SwiftUI

/// Small weather pill beside the notch (always visible); tapping it opens `WeatherForecastPanel` below.
struct WeatherPill: View {
    @ObservedObject var weather: WeatherStore
    let isActive: Bool
    let height: CGFloat
    /// Room left of the notch; the pill must never reach under the camera housing.
    let maxWidth: CGFloat
    /// Top-row scale from Settings; the pill's text and padding grow with the row.
    var scale: CGFloat = 1
    let onToggle: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        compact
            .frame(height: height)
            .background(Capsule().fill(Color(white: isActive ? 0.18 : 0.1)))
            .contentShape(Capsule())
            .onTapGesture {
                weather.current == nil ? onOpenSettings() : onToggle()
            }
            .hoverHint(weather.current == nil ? tr("Weather settings", "Настройки погоды") : nil)
    }

    // MARK: - Compact

    private var compact: some View {
        HStack(spacing: gap) {
            if let current = weather.current {
                conditionIcon(current)
                Text(Self.degrees(current.temperature))
                    .font(.system(size: temperatureSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                // Dropped whole rather than ellipsized: "Дне…" says less than nothing.
                if let city = weather.city, fits(city, beside: current) {
                    Text(city)
                        .font(.system(size: citySize, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            } else {
                Image(systemName: weather.status == .needsLocation ? "location.slash" : "cloud")
                    .font(.system(size: 13 * scale, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                Text(weather.status == .loading ? tr("Weather…", "Погода…") : tr("Set location", "Указать город"))
                    .font(.system(size: citySize, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, sideInset)
        .frame(maxWidth: maxWidth, maxHeight: .infinity, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
    }

    private func conditionIcon(_ current: WeatherStore.Current) -> some View {
        Image(systemName: WeatherCondition.symbol(code: current.code, isDay: current.isDay))
            .symbolRenderingMode(.multicolor)
            .font(.system(size: iconSize))
    }

    private static let gap: CGFloat = 6
    private static let sideInset: CGFloat = 10
    private static let iconSize: CGFloat = 15
    private static let temperatureSize: CGFloat = 14
    private static let citySize: CGFloat = 12.5

    private var gap: CGFloat { Self.gap * scale }
    private var sideInset: CGFloat { Self.sideInset * scale }
    private var iconSize: CGFloat { Self.iconSize * scale }
    private var temperatureSize: CGFloat { Self.temperatureSize * scale }
    private var citySize: CGFloat { Self.citySize * scale }

    /// Measured rather than guessed, so the city appears only when it fits whole.
    private func fits(_ city: String, beside current: WeatherStore.Current) -> Bool {
        let fixed = 2 * sideInset
            + iconSize * 1.4 // a weather glyph is a little wider than its point size
            + 2 * gap
            + Self.width(Self.degrees(current.temperature), size: temperatureSize, weight: .semibold)
        return fixed + Self.width(city, size: citySize, weight: .medium) <= maxWidth
    }

    /// Width the pill needs for the icon and the reading alone, so whatever shares the row
    /// left of the notch can take exactly what is left over.
    static func minWidth(for current: WeatherStore.Current?, scale: CGFloat = 1) -> CGFloat {
        let reading = current.map { degrees($0.temperature) } ?? "00°"
        return 2 * sideInset * scale
            + iconSize * scale * 1.4
            + gap * scale
            + width(reading, size: temperatureSize * scale, weight: .semibold)
            + 2 // slack: the rounded digits measure a hair wider than the system face
    }

    private static func width(_ text: String, size: CGFloat, weight: NSFont.Weight) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        return (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }

    static func degrees(_ value: Double) -> String {
        "\(Int(value.rounded()))°"
    }
}

/// Current conditions and the 7-day forecast, shown below the notch while the pill is active.
struct WeatherForecastPanel: View {
    @ObservedObject var weather: WeatherStore
    let onToggle: () -> Void

    var body: some View {
        expanded
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(white: 0.12))
                    .shadow(color: .black.opacity(0.6), radius: 14, y: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.08), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onTapGesture(perform: onToggle)
    }

    // MARK: - Expanded

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let current = weather.current {
                HStack(spacing: 12) {
                    Image(systemName: WeatherCondition.symbol(code: current.code, isDay: current.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 30))
                    Text(WeatherPill.degrees(current.temperature))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(weather.city ?? "")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(WeatherCondition.title(code: current.code))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .leading, spacing: 3) {
                        detail("thermometer.medium", tr("Feels like", "Ощущается") + " " + WeatherPill.degrees(current.apparentTemperature))
                        detail("wind", String(format: "%.0f", current.windSpeed) + (weather.usesMetric ? tr(" m/s", " м/с") : tr(" mph", " миль/ч")))
                        detail("humidity.fill", "\(Int(current.humidity))%")
                    }
                }

                HStack(spacing: 2) {
                    ForEach(Array(weather.days.enumerated()), id: \.element.id) { index, day in
                        DayColumn(day: day, isToday: index == 0)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding(12)
    }

    private func detail(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 14)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
        }
    }
}

/// One forecast day as a column: weekday, condition, rain chance, high and low.
private struct DayColumn: View {
    let day: WeatherStore.Day
    let isToday: Bool

    private static var weekday: Date.FormatStyle {
        var style = Date.FormatStyle(locale: L10n.locale).weekday(.abbreviated)
        style.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return style
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(isToday ? tr("Today", "Сегодня") : day.date.formatted(Self.weekday).capitalized(with: L10n.locale))
                .font(.system(size: 11, weight: isToday ? .bold : .semibold))
                .foregroundStyle(.white.opacity(isToday ? 1 : 0.7))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Image(systemName: WeatherCondition.symbol(code: day.code))
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 25))
                .frame(height: 30)
            precipitation
                .frame(height: 13)
            Spacer(minLength: 0)
            Text(WeatherPill.degrees(day.max))
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(WeatherPill.degrees(day.min))
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white.opacity(isToday ? 0.07 : 0))
        )
    }

    @ViewBuilder
    private var precipitation: some View {
        if let chance = day.precipitationChance, chance >= 20 {
            HStack(spacing: 2) {
                Image(systemName: "drop.fill")
                    .font(.system(size: 8))
                Text("\(chance)%")
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(.cyan)
            .lineLimit(1)
        } else {
            Color.clear
        }
    }
}

/// Union of the weather pill and forecast panel frames in the island's coordinate space,
/// used to close the forecast once the cursor leaves both.
struct WeatherFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .null
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = value.union(nextValue()) }
}

extension View {
    func reportsWeatherFrame() -> some View {
        background(GeometryReader { geo in
            Color.clear.preference(key: WeatherFrameKey.self, value: geo.frame(in: .named(IslandRootView.coordinateSpace)))
        })
    }
}
