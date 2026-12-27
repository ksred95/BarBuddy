import AppKit
import BarBuddyCore
import Charts
import SwiftUI

/// What the weather window is showing.
@MainActor @Observable
final class WeatherPage {
    enum Chart: String, CaseIterable { case temperature = "Temperature", rain = "Rain", wind = "Wind" }

    var place: WeatherPlace? { didSet { if place?.id != oldValue?.id { day = nil; hovered = nil; if let place { WeatherStore.shared.last = place } } } }
    var chart = Chart.temperature { didSet { hovered = nil } }
    /// The start of the day in the chart, or nil for the next 24 hours.
    var day: Date? { didSet { hovered = nil } }
    /// The hour under the pointer.
    var hovered: Date?
    var search = "" { didSet { if search != oldValue { look() } } }
    private(set) var suggestions: [WeatherPlace] = []
    private(set) var isLooking = false
    private(set) var problem: String?
    private(set) var selected = 0
    private(set) var focusRequests = 0
    @ObservationIgnored private var looking: Task<Void, Never>?

    func focus() { focusRequests += 1 }

    private func look() {
        looking?.cancel(); problem = nil; selected = 0
        let typed = search.trimmingCharacters(in: .whitespaces)
        guard typed.count > 1 else { suggestions = []; isLooking = false; return }
        isLooking = true
        looking = Task {
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            // "Rain in Oslo" works here too.
            let name = WeatherPhrase.read(typed, always: true)?.place ?? typed
            do {
                let found = try await WeatherStore.shared.find(name.isEmpty ? typed : name)
                guard !Task.isCancelled else { return }
                suggestions = found; problem = found.isEmpty ? "No places found" : nil
            } catch { guard !Task.isCancelled else { return }; suggestions = []; problem = "No internet connection" }
            isLooking = false
        }
    }

    func move(_ step: Int) { selected = min(max(0, selected + step), max(0, suggestions.count - 1)) }
    func hover(_ i: Int) { selected = i }
    func open(_ place: WeatherPlace) {
        self.place = place; search = ""; suggestions = []
        Task { await WeatherStore.shared.refresh([place]) }
    }
    /// Return opens the picked one, waiting for it if it's still being found.
    func submit() {
        if !isLooking, suggestions.indices.contains(selected) { open(suggestions[selected]); return }
        guard let looking, isLooking else { return }
        let typed = search
        Task { await looking.value; if search == typed, suggestions.indices.contains(selected) { open(suggestions[selected]) } }
    }
    func escape() -> Bool { if search.isEmpty { return false }; search = ""; return true }
}

/// The weather in depth, with a search box and the favourites beside it.
@MainActor
final class WeatherWindow: NSObject, NSWindowDelegate {
    private(set) var window: NSWindow?
    let page = WeatherPage()
    private var ticking: Task<Void, Never>?

    func show(_ place: WeatherPlace? = nil, _ phrase: WeatherPhrase = WeatherPhrase()) {
        guard Preferences.shared.weatherEnabled else { return }
        let store = WeatherStore.shared
        page.search = ""
        page.place = place ?? page.place ?? store.last ?? store.favourites.first
        page.chart = switch phrase.focus { case .rain, .snow: .rain; case .wind: .wind; default: .temperature }
        page.day = nil
        // Opens at the day that was asked about.
        if phrase.day != .now, phrase.day != .today, phrase.day != .week, let place, let forecast = store.forecast(place) {
            let day = forecast.days(phrase.day).first?.date
            if day != forecast.days(.today).first?.date { page.day = day }
        }
        if window == nil {
            let made = NSWindow(contentViewController: NSHostingController(rootView: WeatherView(page: page)))
            made.title = "Weather"; made.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            made.titlebarAppearsTransparent = true; made.titleVisibility = .hidden
            made.isReleasedWhenClosed = false; made.delegate = self
            made.collectionBehavior = [.moveToActiveSpace, .fullScreenPrimary]
            made.setContentSize(NSSize(width: 940, height: 720)); made.contentMinSize = NSSize(width: 800, height: 480)
            made.center()
            window = made
            followSetting()
        }
        ticking?.cancel()
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if window?.occlusionState.contains(.visible) != false { await store.refresh(store.favourites + [page.place].compactMap { p in p.flatMap { p in store.isFavourite(p) ? nil : p } }) }
                try? await Task.sleep(for: .seconds(300))
            }
        }
        if page.place == nil { page.focus() }
        #if DEBUG
        if SelfCheck.isRunning { window?.orderFrontRegardless(); return }
        #endif
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Turning weather off in Settings closes its window.
    private func followSetting() {
        let isOn = withObservationTracking { Preferences.shared.weatherEnabled } onChange: { [weak self] in Task { @MainActor in self?.followSetting() } }
        if !isOn { window?.close() }
    }

    /// Lets go of everything, so nothing is fetched or kept up to date out of sight.
    func windowWillClose(_ notification: Notification) {
        ticking?.cancel(); ticking = nil
        let closing = window
        window = nil
        // After the window has finished with it.
        Task { closing?.contentViewController = nil }
    }
}

struct WeatherView: View {
    @Bindable var page: WeatherPage
    private var store: WeatherStore { .shared }
    private var units: WeatherUnits { Preferences.shared.weatherUnits }

    var body: some View {
        HStack(spacing: 0) {
            side.frame(width: 264)
            Divider()
            Group {
                if let place = page.place {
                    if let forecast = store.forecast(place) { detail(place, forecast) }
                    else { waiting(place) }
                } else { welcome }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .font(.bar(13)).ignoresSafeArea()
        .frame(minWidth: 800, minHeight: 480)
        .background(.background)
    }

    private func waiting(_ place: WeatherPlace) -> some View {
        VStack(spacing: 10) {
            Text(place.name).font(.bar(26, .semibold))
            if store.hasFailed {
                Text("The forecast couldn't be fetched. Check your internet connection.").foregroundStyle(Theme.quiet)
                Button("Try Again") { Task { await store.refresh([place], force: true) } }
            } else { TypingDots(color: Theme.weather) }
        }
    }

    private var welcome: some View {
        VStack(spacing: 10) {
            SkyIcon(sky: Sky(2), size: 54)
            Text("Search for a place to see its weather").font(.bar(18, .semibold))
            Text("Star the ones you like, then just type “weather” in the bar to see them all.").foregroundStyle(Theme.quiet)
        }
    }

    // MARK: Search and favourites

    private var side: some View {
        VStack(alignment: .leading, spacing: 0) {
            SearchBox(page: page).frame(height: 30).padding(.horizontal, 14).padding(.top, 44).padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    if page.search.trimmingCharacters(in: .whitespaces).count > 1 { results } else { favourites }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top).background(.background.secondary)
    }

    @ViewBuilder private var results: some View {
        if let problem = page.problem { Text(problem).foregroundStyle(Theme.quiet).padding(10) }
        else if page.suggestions.isEmpty { TypingDots(color: Theme.weather).padding(8) }
        ForEach(Array(page.suggestions.enumerated()), id: \.element.id) { i, place in
            HStack(spacing: 0) {
                Button { page.open(place) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill").font(.system(size: 17)).foregroundStyle(Theme.quiet)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(place.name).font(.bar(14)).lineLimit(1)
                            Text(place.detail).font(.bar(11)).foregroundStyle(Theme.quiet).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 9).frame(height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                FavouriteStar(place: place, size: 13)
            }
            .background(Theme.brightWeather.opacity(page.selected == i ? 0.2 : 0), in: .rect(cornerRadius: 10))
            .onHover { if $0 { page.hover(i) } }.accessibilityAddTraits(page.selected == i ? .isSelected : [])
        }
    }

    @ViewBuilder private var favourites: some View {
        Text("Favourites").font(.bar(11.5, .semibold)).foregroundStyle(Theme.quiet).padding(.leading, 9).padding(.bottom, 2)
        if store.favourites.isEmpty { Text("Click the star beside a place to keep it here.").foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 9) }
        ForEach(store.favourites) { place in
            let forecast = store.forecast(place), isShown = page.place?.id == place.id
            Button { page.open(place) } label: {
                HStack(spacing: 8) {
                    if let forecast { SkyIcon(sky: forecast.now.sky, size: 17) } else { Color.clear.frame(width: 25, height: 21) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(place.name).font(.bar(14, isShown ? .semibold : .regular)).lineLimit(1)
                        Text(forecast.map { "\($0.clock(Date()))  ·  \($0.now.sky.name)" } ?? place.detail).font(.bar(11)).foregroundStyle(Theme.quiet).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let forecast { Text(units.temperature(forecast.now.temperature)).font(.bar(19, .semibold)).monospacedDigit() }
                }
                .padding(.horizontal, 9).frame(height: 50)
                .background(Theme.brightWeather.opacity(isShown ? 0.2 : 0), in: .rect(cornerRadius: 10)).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityAddTraits(isShown ? .isSelected : [])
            .contextMenu {
                Button("Move Up") { store.move(place, by: -1) }.disabled(store.favourites.first == place)
                Button("Move Down") { store.move(place, by: 1) }.disabled(store.favourites.last == place)
                Divider()
                Button("Remove from Favourites") { store.toggle(place) }
            }
        }
    }

    // MARK: One place

    private func detail(_ place: WeatherPlace, _ f: Forecast) -> some View {
        let today = f.days(.today).first
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(place.name).font(.bar(28, .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        Text([place.detail, f.zone.secondsFromGMT() == TimeZone.current.secondsFromGMT() ? "" : "\(f.clock(Date())) there"].filter { !$0.isEmpty }.joined(separator: "  ·  ")).font(.bar(13)).foregroundStyle(Theme.quiet)
                    }
                    Spacer()
                    FavouriteStar(place: place, size: 20)
                }
                HStack(spacing: 20) {
                    SkyIcon(sky: f.now.sky, size: 58)
                    Text(units.temperature(f.now.temperature)).font(.bar(68, .semibold)).fixedSize()
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.now.sky.name).font(.bar(20, .semibold))
                        Text("Feels like \(units.temperature(f.now.feels))" + (today.map { "  ·  High \(units.temperature($0.high)), low \(units.temperature($0.low))" } ?? "")).foregroundStyle(Theme.quiet)
                        Label(f.rainNews(), systemImage: "umbrella.fill").foregroundStyle(Theme.quiet)
                    }
                }
                .accessibilityElement(children: .combine)
                box { HourChart(page: page, forecast: f, units: units) }
                box { DayList(page: page, forecast: f, units: units) }
                tiles(f, today)
                HStack {
                    Link(WeatherStore.credit.name, destination: WeatherStore.credit.url).underline()
                    Spacer()
                    Text(store.hasFailed ? "Couldn't update. From \(f.fetched.formatted(date: .omitted, time: .shortened))" : "Updated at \(f.fetched.formatted(date: .omitted, time: .shortened))").foregroundStyle(store.hasFailed ? AnyShapeStyle(.orange) : AnyShapeStyle(Theme.quiet))
                }
                .font(.bar(11.5)).foregroundStyle(Theme.quiet)
            }
            .padding(.horizontal, 26).padding(.top, 36).padding(.bottom, 22)
        }
    }

    private func box<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.05), in: .rect(cornerRadius: 18))
    }

    private func tiles(_ f: Forecast, _ today: Forecast.Day?) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            if let today {
                tile("Rain today", "drop.fill", units.rain(today.rain), today.chance.map { "\(Int($0))% chance" } ?? "")
                if let rise = today.sunrise, let set = today.sunset, let light = today.daylight {
                    tile("Sunrise and sunset", "sunrise.fill", "\(f.clock(rise)) – \(f.clock(set))", "\(Int(light) / 3600) hr \(Int(light) % 3600 / 60) min of daylight")
                } else { tile("Sunrise and sunset", "sunrise.fill", "None today", "The sun doesn't rise or set") }
            }
            tile("Wind", "wind", units.speed(f.now.wind), "From the \(Forecast.from(f.now.windFrom))" + (f.now.gusts.map { ", gusts \(units.speed($0))" } ?? ""))
            tile("Humidity", "humidity.fill", "\(Int(f.now.humidity))%", "How damp the air is")
            if let uv = today?.uv { tile("UV", "sun.max.fill", "\(Int(uv.rounded()))  \(Forecast.uvWord(uv))", uv.rounded() >= 3 ? "Sun cream is a good idea" : "Today's highest") }
            if let pressure = f.now.pressure { tile("Pressure", "gauge.with.dots.needle.50percent", "\(Int(pressure.rounded())) hPa", pressure < 1000 ? "Low, often unsettled" : pressure > 1020 ? "High, often settled" : "About average") }
        }
    }

    private func tile(_ name: String, _ symbol: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(name, systemImage: symbol).font(.bar(11.5)).foregroundStyle(Theme.quiet).lineLimit(1)
            Text(value).font(.bar(19, .semibold)).lineLimit(1).minimumScaleFactor(0.6)
            Text(note).font(.bar(11.5)).foregroundStyle(Theme.quiet).lineLimit(2, reservesSpace: true)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.05), in: .rect(cornerRadius: 16)).accessibilityElement(children: .combine)
    }
}

/// Hour by hour, with the exact figures for whichever hour the pointer is over.
private struct HourChart: View {
    @Bindable var page: WeatherPage
    var forecast: Forecast
    var units: WeatherUnits

    private var hours: [Forecast.Hour] {
        guard let day = page.day else { return forecast.next(24) }
        let c = forecast.calendar()
        return forecast.hours.filter { c.isDate($0.time, inSameDayAs: day) }
    }
    private func value(_ h: Forecast.Hour) -> Double {
        switch page.chart {
        case .temperature: units.fahrenheit ? h.temperature * 9 / 5 + 32 : h.temperature
        case .rain: units.inches ? h.rain / 25.4 : h.rain
        case .wind: switch units.wind { case .mph: h.wind / 1.609344; case .kmh: h.wind; case .ms: h.wind / 3.6 }
        }
    }
    private var color: Color { page.chart == .temperature ? Color.orange : page.chart == .rain ? Color.blue : Color.teal }
    private var unit: String { page.chart == .temperature ? "°" : page.chart == .rain ? (units.inches ? "in" : "mm") : units.wind == .mph ? "mph" : units.wind == .kmh ? "km/h" : "m/s" }

    var body: some View {
        let hours = hours, picked = page.hovered.flatMap { at in hours.last { $0.time <= at } }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(page.day.map { forecast.dayName($0) } ?? "Next 24 hours").font(.bar(15, .semibold))
                if page.day != nil { Button("Back to now") { page.day = nil }.buttonStyle(.link) }
                Spacer()
                Picker("Show", selection: $page.chart) { ForEach(WeatherPage.Chart.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            // Always there, so the chart doesn't jump as the pointer moves over it.
            Text(picked.map { h in
                "\(forecast.hour(h.time)):  \(units.temperature(h.temperature)), \(h.sky.name.lowercased()), \(units.rain(h.rain)) of rain" + (h.chance.map { " (\(Int($0))% chance)" } ?? "") + ", wind \(units.speed(h.wind))"
            } ?? "Point at the chart for the details of any hour").font(.bar(12.5)).foregroundStyle(picked == nil ? AnyShapeStyle(Theme.quiet) : AnyShapeStyle(.primary)).lineLimit(1)
            Chart {
                ForEach(hours) { h in
                    if page.chart == .rain {
                        BarMark(x: .value("Hour", h.time.addingTimeInterval(1800)), y: .value("Rain", value(h)), width: 12).foregroundStyle(color).clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                            .opacity(picked == nil || picked?.id == h.id ? 1 : 0.45)
                    } else {
                        LineMark(x: .value("Hour", h.time.addingTimeInterval(1800)), y: .value(page.chart.rawValue, value(h))).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round)).interpolationMethod(.monotone)
                    }
                }
                if let picked, page.chart != .rain {
                    RuleMark(x: .value("Hour", picked.time.addingTimeInterval(1800))).foregroundStyle(.primary.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1))
                    PointMark(x: .value("Hour", picked.time.addingTimeInterval(1800)), y: .value(page.chart.rawValue, value(picked))).foregroundStyle(color).symbolSize(70)
                }
            }
            .chartXSelection(value: $page.hovered)
            .chartXScale(domain: (hours.first?.time ?? Date())...(hours.last?.time.addingTimeInterval(3600) ?? Date()))
            .chartYScale(domain: scale(hours))
            .chartXAxis {
                AxisMarks(values: hours.enumerated().filter { $0.offset % 3 == 0 }.map { $0.element.time.addingTimeInterval(1800) }) { mark in
                    if let at = mark.as(Date.self), let h = hours.last(where: { $0.time <= at }) {
                        AxisValueLabel(anchor: .top) { VStack(spacing: 3) { SkyIcon(sky: h.sky, size: 14); Text(forecast.hour(h.time)).font(.bar(10.5)).foregroundStyle(Theme.quiet).fixedSize() } }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { mark in
                    AxisGridLine().foregroundStyle(.primary.opacity(0.1))
                    if let n = mark.as(Double.self) { AxisValueLabel { Text(n.formatted(.number.precision(.fractionLength(0...2))) + (unit == "°" ? "°" : " \(unit)")).font(.bar(10.5)).foregroundStyle(Theme.quiet) } }
                }
            }
            .frame(height: 190)
            .overlay { if page.chart == .rain, hours.allSatisfy({ $0.rain < 0.05 }) { Text("No rain expected").font(.bar(14)).foregroundStyle(Theme.quiet).padding(.bottom, 40).allowsHitTesting(false) } }
        }
    }

    private func scale(_ hours: [Forecast.Hour]) -> ClosedRange<Double> {
        let all = hours.map(value), low = all.min() ?? 0, high = all.max() ?? 1
        switch page.chart {
        // Drizzle shouldn't fill the chart, so there's always at least a little height.
        case .rain: return 0...max(high * 1.1, units.inches ? 0.08 : 2)
        case .wind: return 0...max(high * 1.15, 10)
        case .temperature: return (low - 2).rounded(.down)...(high + 2).rounded(.up)
        }
    }
}

/// The next ten days, each with its range beside the others'. Clicking one puts it in the chart.
private struct DayList: View {
    @Bindable var page: WeatherPage
    var forecast: Forecast
    var units: WeatherUnits

    var body: some View {
        let days = Array(forecast.days.filter { $0.date >= (forecast.days(.today).first?.date ?? .distantPast) }), low = days.map(\.low).min() ?? 0, span = max(1, (days.map(\.high).max() ?? 1) - low)
        VStack(alignment: .leading, spacing: 2) {
            Text("Next \(days.count) days").font(.bar(15, .semibold)).padding(.bottom, 6)
            ForEach(days) { day in
                let isToday = day.id == days.first?.id, isPicked = page.day == day.date
                Button { page.day = isToday || isPicked ? nil : day.date } label: {
                    HStack(spacing: 12) {
                        Text(forecast.dayName(day.date)).font(.bar(14, isPicked ? .semibold : .regular)).frame(width: 96, alignment: .leading)
                        SkyIcon(sky: day.sky, size: 17)
                        Text(day.sky.name).foregroundStyle(Theme.quiet).lineLimit(1).frame(width: 104, alignment: .leading)
                        Text(day.rain >= 0.05 ? units.rain(day.rain) : "–").monospacedDigit().foregroundStyle(day.rain >= 0.05 ? AnyShapeStyle(.primary) : AnyShapeStyle(Theme.quiet)).frame(width: 58, alignment: .trailing)
                        Text(day.chance.map { "\(Int($0))%" } ?? "").monospacedDigit().foregroundStyle(Theme.quiet).frame(width: 38, alignment: .trailing)
                        Text(units.temperature(day.low)).monospacedDigit().foregroundStyle(Theme.quiet).frame(width: 36, alignment: .trailing)
                        GeometryReader { g in
                            let start = (day.low - low) / span * g.size.width, width = max(6, (day.high - day.low) / span * g.size.width)
                            Capsule().fill(.primary.opacity(0.08))
                            Capsule().fill(.orange).frame(width: min(width, g.size.width - start)).offset(x: start)
                        }
                        .frame(height: 6).frame(minWidth: 50)
                        Text(units.temperature(day.high)).font(.bar(14, .semibold)).monospacedDigit().frame(width: 36, alignment: .trailing)
                    }
                    .padding(.horizontal, 8).frame(height: 34)
                    .background(Theme.brightWeather.opacity(isPicked ? 0.18 : 0), in: .rect(cornerRadius: 9)).contentShape(.rect)
                }
                .buttonStyle(.plain).help("Show \(forecast.dayName(day.date)) in the chart")
                .accessibilityLabel("\(forecast.dayName(day.date)): \(day.sky.name), high \(units.temperature(day.high)), low \(units.temperature(day.low)), \(units.rain(day.rain)) of rain")
            }
            .padding(.horizontal, -8)
        }
    }
}

/// Apple's own search box, which hands the arrow keys and Return to the suggestions.
private struct SearchBox: NSViewRepresentable {
    var page: WeatherPage

    func makeCoordinator() -> Coordinator { Coordinator(page) }
    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search for a place"; field.controlSize = .large; field.delegate = context.coordinator
        return field
    }
    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != page.search { field.stringValue = page.search }
        if context.coordinator.focusSeen != page.focusRequests {
            context.coordinator.focusSeen = page.focusRequests
            DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
        }
    }

    @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
        let page: WeatherPage
        var focusSeen = 0
        init(_ page: WeatherPage) { self.page = page }
        func controlTextDidChange(_ note: Notification) { if let field = note.object as? NSSearchField { page.search = field.stringValue } }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)): page.submit()
            case #selector(NSResponder.moveDown(_:)): page.move(1)
            case #selector(NSResponder.moveUp(_:)): page.move(-1)
            case #selector(NSResponder.cancelOperation(_:)): return page.escape()
            default: return false
            }
            return true
        }
    }
}
