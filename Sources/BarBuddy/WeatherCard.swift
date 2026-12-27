import BarBuddyCore
import SwiftUI

/// A sky symbol in its natural colours: yellow sun, blue rain, and clouds that show on any background.
struct SkyIcon: View {
    var sky: Sky
    var size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let cloud = scheme == .dark ? Color(white: 0.92) : Color(white: 0.6), sun = Color(red: 1, green: 0.78, blue: 0.1), rain = Color(red: 0.25, green: 0.65, blue: 1), moon = scheme == .dark ? Color(red: 0.98, green: 0.92, blue: 0.7) : Color(red: 0.45, green: 0.45, blue: 0.75)
        let name = sky.symbol
        let (a, b, c): (Color, Color, Color) = switch name {
        case "sun.max.fill": (sun, sun, sun)
        case "moon.stars.fill": (moon, moon.opacity(0.7), moon)
        case "cloud.sun.fill", "cloud.sun.rain.fill": (cloud, sun, rain)
        case "cloud.moon.fill", "cloud.moon.rain.fill": (cloud, moon, rain)
        case "cloud.bolt.rain.fill": (cloud, sun, rain)
        case "cloud.fog.fill": (cloud, cloud.opacity(0.6), cloud)
        default: (cloud, rain, rain)
        }
        Image(systemName: name).symbolRenderingMode(.palette).foregroundStyle(a, b, c).font(.system(size: size)).frame(width: size * 1.5, height: size * 1.25)
            .accessibilityLabel(sky.name)
    }
}

/// The star that keeps a place as a favourite.
struct FavouriteStar: View {
    var place: WeatherPlace
    var size: CGFloat = 16
    var pressed: () -> Void = {}

    var body: some View {
        let store = WeatherStore.shared, isOn = store.isFavourite(place), isFull = store.isFull && !isOn
        Button { store.toggle(place); pressed() } label: {
            Image(systemName: isOn ? "star.fill" : "star").font(.system(size: size, weight: .semibold)).foregroundStyle(isOn ? AnyShapeStyle(Theme.brightWeather) : AnyShapeStyle(Theme.quiet))
                .contentTransition(.symbolEffect(.replace)).frame(width: size + 14, height: size + 14).contentShape(.rect)
        }
        .buttonStyle(SpringPress()).disabled(isFull).opacity(isFull ? 0.4 : 1)
        .help(isFull ? "You have \(WeatherStore.most) favourites, the most there can be" : isOn ? "Remove from favourites" : "Add to favourites")
        .accessibilityLabel(isOn ? "Remove \(place.name) from favourites" : "Add \(place.name) to favourites")
    }
}

/// The box under the bar: one place, or all the favourites.
struct WeatherCard: View {
    var model: BarModel
    var phrase: WeatherPhrase
    private var store: WeatherStore { .shared }
    private var units: WeatherUnits { Preferences.shared.weatherUnits }

    var body: some View {
        if phrase.place.isEmpty { if store.favourites.isEmpty { noFavourites } else { favourites } }
        else if let place = model.weatherPlace { single(place) }
        else {
            switch model.weatherSearch {
            case .nothing: words("I couldn't find “\(phrase.place)”", "Check the spelling, or add its country, like “Bedford UK”.")
            case .offline: words("I can't reach the weather", "Check your internet connection, then try again.")
            default: HStack(spacing: 12) { TypingDots(color: Theme.weather); Text("Looking for “\(phrase.place)”").font(.bar(14)).foregroundStyle(Theme.quiet).lineLimit(1) }
            }
        }
    }

    private func words(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.bar(17, .semibold)).lineLimit(1)
            Text(detail).font(.bar(12.5)).foregroundStyle(Theme.quiet)
        }
    }

    private var openButton: some View {
        Button { model.showWeather() } label: { Label("More", systemImage: "return").font(.bar(13, .semibold)).foregroundStyle(.black) }
            .buttonStyle(.glassProminent).tint(Theme.brightWeather).fixedSize()
    }

    private var noFavourites: some View {
        HStack(spacing: 12) {
            words("No favourite places yet", "Type a place, like “Bedford weather”, or press Return to search.")
            Spacer(); openButton
        }
    }

    // MARK: One place

    @ViewBuilder private func single(_ place: WeatherPlace) -> some View {
        let forecast = store.forecast(place), summary = forecast?.summary(phrase.focus, phrase.day, units)
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(place.name).font(.bar(17, .semibold)).lineLimit(1)
                Text([place.detail, summary?.when ?? ""].filter { !$0.isEmpty }.joined(separator: "  ·  ")).font(.bar(12.5)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            Spacer(minLength: 8)
            FavouriteStar(place: place) { model.keepTyping() }
            openButton
        }
        if let summary {
            HStack(spacing: 14) {
                SkyIcon(sky: summary.sky, size: 34)
                Text(summary.big).font(.bar(38, .semibold)).lineLimit(1).fixedSize().contentTransition(.numericText())
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.title).font(.bar(15, .semibold)).lineLimit(1)
                    Text(summary.detail).font(.bar(12.5)).foregroundStyle(Theme.quiet).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .accessibilityElement(children: .combine)
            cells(summary.cells)
        } else if forecast != nil { words("That's too far ahead", "Forecasts go up to 10 days ahead.") }
        else if store.hasFailed { words("I can't get the forecast", "Check your internet connection, then try again.") }
        else { TypingDots(color: Theme.weather) }
        if model.weatherMatches.count > 1 { others }
        if let forecast, store.hasFailed { Text("Couldn't update. This is from \(forecast.fetched.formatted(.relative(presentation: .named))).").font(.bar(11.5)).foregroundStyle(.orange) }
    }

    private func cells(_ cells: [WeatherSummary.Cell]) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                VStack(spacing: 4) {
                    Text(cell.label).font(.bar(11.5)).foregroundStyle(Theme.quiet).lineLimit(1)
                    if let sky = cell.sky { SkyIcon(sky: sky, size: 15) }
                    Text(cell.value).font(.bar(14, .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    if let note = cell.note { Text(note).font(.bar(11)).foregroundStyle(Theme.quiet).monospacedDigit().lineLimit(1) }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8).padding(.horizontal, 3)
                .background(.primary.opacity(0.06), in: .rect(cornerRadius: 12)).accessibilityElement(children: .combine)
            }
        }
    }

    /// Other places by the same name, in case it isn't the one that was meant.
    private var others: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.up.arrow.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.quiet).accessibilityHidden(true)
            ForEach(Array(model.weatherMatches.prefix(4).enumerated()), id: \.element.id) { i, place in
                let isPicked = model.weatherPlace == place
                Button { _ = model.moveSelection(i - model.selectedWeather); model.keepTyping() } label: {
                    Text(place.region.map { $0 == place.name ? place.country ?? $0 : $0 } ?? place.country ?? place.name).font(.bar(11.5, isPicked ? .semibold : .regular)).lineLimit(1)
                        .padding(.horizontal, 10).frame(height: 24).background(isPicked ? Theme.brightWeather.opacity(0.24) : Color.primary.opacity(0.06), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(SpringPress()).accessibilityLabel("\(place.name), \(place.detail)").accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
    }

    // MARK: Favourites

    private var favourites: some View {
        VStack(spacing: 2) {
            ForEach(Array(store.favourites.enumerated()), id: \.element.id) { i, place in
                let isPicked = model.selectedWeather == i, summary = store.forecast(place)?.summary(phrase.focus, phrase.day, units)
                Button { model.showWeather(place) } label: {
                    HStack(spacing: 12) {
                        if let summary { SkyIcon(sky: summary.sky, size: 20) } else { Color.clear.frame(width: 30, height: 25) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(place.name).font(.bar(15, isPicked ? .semibold : .regular)).lineLimit(1)
                            Text(summary.map { [phrase.day == .now && phrase.focus == .overview ? "" : $0.when, $0.title].filter { !$0.isEmpty }.joined(separator: "  ·  ") } ?? place.detail).font(.bar(11.5)).foregroundStyle(Theme.quiet).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        if let summary {
                            // In the plain list, the day's high and low sit beside the temperature now.
                            if phrase.focus == .overview, phrase.day == .now, let today = store.forecast(place)?.days(.today).first {
                                Text("\(units.temperature(today.high)) / \(units.temperature(today.low))").font(.bar(12.5)).foregroundStyle(Theme.quiet).monospacedDigit()
                            }
                            Text(summary.big).font(.bar(20, .semibold)).monospacedDigit().lineLimit(1).frame(minWidth: 52, alignment: .trailing)
                        } else if store.hasFailed { Text("Can't update").font(.bar(12)).foregroundStyle(.orange) }
                    }
                    .padding(.horizontal, 10).frame(height: 46)
                    .background(Theme.brightWeather.opacity(isPicked ? 0.2 : 0), in: .rect(cornerRadius: 12)).contentShape(.rect)
                }
                .buttonStyle(.plain).onHover { if $0 { model.hoverWeather(i) } }.accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .padding(.horizontal, -10).padding(.vertical, -4)
    }
}
