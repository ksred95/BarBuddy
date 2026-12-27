import AppKit
import BarBuddyCore
import SwiftUI

enum BarFont: String, CaseIterable {
    case futura, avenir, din, system, rounded, wide

    var name: String {
        switch self {
        case .system: "SF Pro"
        case .rounded: "SF Rounded"
        case .wide: "SF Wide"
        case .avenir: "Avenir Next"
        case .futura: "Futura"
        case .din: "DIN"
        }
    }

    func nsFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        let strong = weight.rawValue > NSFont.Weight.regular.rawValue
        switch self {
        case .system: return system
        case .rounded: return system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? system
        case .wide: return .systemFont(ofSize: size * 0.92, weight: weight, width: .expanded)
        case .avenir: return NSFont(name: strong ? "AvenirNext-DemiBold" : "AvenirNext-Medium", size: size) ?? system
        case .futura: return NSFont(name: "Futura-Medium", size: size) ?? system
        case .din: return NSFont(name: "DINAlternate-Bold", size: size) ?? system
        }
    }

    /// How far capital letters sit below the middle of a line in this font.
    func opticalShift(_ size: CGFloat) -> CGFloat {
        let f = nsFont(size)
        return (f.ascender + f.descender - f.capHeight) / 2
    }

    func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font { Font(nsFont(size, weight) as CTFont) }
}

extension Font {
    /// The font chosen in Settings, used for everything in the bar.
    @MainActor static func bar(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font { Preferences.shared.font.font(size, weight) }
}

enum Theme {
    /// Two purples, lighter in dark mode so they stay easy to read.
    static let autoGradient = LinearGradient(colors: [purple(light: (0.62, 0.36, 0.98), dark: (0.86, 0.72, 1)), purple(light: (0.40, 0.20, 0.88), dark: (0.68, 0.52, 1))],
                                             startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Polished metal: a bright top, a dark band across the middle, and light bouncing back below.
    static let gearGradient = LinearGradient(stops: [(0, 0.42, 1), (0.3, 0.3, 0.86), (0.49, 0.2, 0.6), (0.52, 0.02, 0.34), (0.75, 0.24, 0.62), (1, 0.5, 0.95)]
        .map { .init(color: grey(light: $0.1, dark: $0.2), location: $0.0) }, startPoint: UnitPoint(x: 0.3, y: 0.05), endPoint: UnitPoint(x: 0.7, y: 0.95))
    private static func grey(light: CGFloat, dark: CGFloat) -> Color { purple(light: (light, light, light), dark: (dark, dark, dark)) }

    /// Quieter text that still reads clearly on tinted glass.
    static let quiet = Color.primary.opacity(0.68)

    private static func purple(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) {
            let c = $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }

    static let sum = Color.blue
    static let money = Color.mint
    /// Yellow, deeper in light mode so it can still be read.
    static let weather = purple(light: (0.95, 0.7, 0), dark: (1, 0.84, 0.16))
    /// For shapes, which show up well enough to be a proper yellow everywhere.
    static let brightWeather = Color(red: 1, green: 0.8, blue: 0.08)
    /// The green of a pitch, more yellow than a reminder's.
    static let sport = purple(light: (0.33, 0.55, 0), dark: (0.68, 0.9, 0.2))
    static let brightSport = Color(red: 0.6, green: 0.85, blue: 0.1)
    static let news = Color.pink
    static let apps = Color.teal
    /// A deep purple, lifted in dark mode so it can still be read.
    static let ask = purple(light: (0.34, 0.09, 0.62), dark: (0.66, 0.42, 1))
    /// White, as asked for, except in light mode, where it would vanish against the glass.
    static let clips = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .white : .black.withAlphaComponent(0.8) })

    static func accent(_ mode: EntryMode, _ kind: EntryKind?) -> Color {
        switch mode {
        case .calendar: .red
        case .reminder: .green
        case .stopwatch, .timer, .pomodoro: timer
        case .calculator: sum
        case .currency: money
        case .weather: weather
        case .sport: sport
        case .news: news
        case .apps: apps
        case .ask: ask
        case .auto: kind == nil ? .purple : kind == .event ? .red : .green
        }
    }

    static func nsColor(_ meaning: Meaning) -> NSColor {
        switch meaning {
        case .when: .systemOrange
        case .repeats: .systemPink
        case .place: .systemTeal
        case .container: .systemPurple
        case .priority: .systemRed
        case .alert: .systemIndigo
        case .notes, .link: .systemBlue
        }
    }
    static func color(_ meaning: Meaning) -> Color { Color(nsColor: nsColor(meaning)) }
}

/// A small page with a red top, like the Calendar icon.
struct CalendarGlyph: View {
    var body: some View {
        VStack(spacing: 0) {
            Color.red.frame(height: 6)
            Text(Date(), format: .dateTime.day()).font(.system(size: 10, weight: .bold)).foregroundStyle(.black)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.white)
        }
        .frame(width: 20, height: 20).clipShape(.rect(cornerRadius: 5))
        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
    }
}

/// The picture for each kind of timer.
struct TimerGlyph: View {
    var kind: TimerKind
    var size: CGFloat = 16

    var body: some View {
        switch kind {
        case .stopwatch: Image(systemName: "stopwatch").font(.system(size: size, weight: .semibold))
        case .timer: Image(systemName: "timer").font(.system(size: size, weight: .semibold))
        case .pomodoro:
            // Pomodoro is Italian for tomato.
            ZStack(alignment: .top) {
                Ellipse().strokeBorder(lineWidth: size * 0.115).frame(width: size * 1.08, height: size * 0.94).padding(.top, size * 0.2)
                Image(systemName: "leaf.fill").font(.system(size: size * 0.46)).offset(x: size * 0.16, y: -size * 0.12)
            }
            .accessibilityHidden(true)
        }
    }
}

extension TimerKind {
    var name: String { switch self { case .stopwatch: "Stopwatch"; case .pomodoro: "Pomodoro"; case .timer: "Timer" } }
}

/// A white card with green ticks.
struct ReminderGlyph: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2.5) {
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: 2) {
                    Circle().fill(Color(red: 0.13, green: 0.72, blue: 0.3)).frame(width: 4, height: 4)
                    Capsule().fill(Color(red: 0.13, green: 0.72, blue: 0.3).opacity(i == 2 ? 0.5 : 0.8)).frame(width: 8, height: 2)
                }
            }
        }
        .frame(width: 20, height: 20).background(.white, in: .rect(cornerRadius: 5))
        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
    }
}

/// Three bouncing dots, as when someone is typing in Messages.
struct TypingDots: View {
    var color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { time in
            let t = time.date.timeIntervalSinceReferenceDate
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    let wave = reduceMotion ? 0.5 : (sin(t * 7 - Double(i) * 0.9) + 1) / 2
                    Circle().fill(color).frame(width: 7, height: 7).opacity(0.35 + 0.65 * wave).offset(y: 2 - 4 * wave)
                }
            }
        }
        .padding(.horizontal, 12).frame(height: 26)
        .background(color.opacity(0.14), in: .capsule)
        .accessibilityLabel("Working it out")
    }
}

/// Lays buttons out in a row, wrapping when they don't fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 7

    private func arrange(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height); widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + line))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, arrange(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
}

extension View {
    func glassPanel(radius: CGFloat) -> some View {
        glassEffect(.regular, in: .rect(cornerRadius: radius)).background { SoftShadow(shape: RoundedRectangle(cornerRadius: radius)) }
    }
}

/// A shadow like Spotlight's. The middle is cut out so it doesn't darken the glass,
/// and it reaches no further up than the gap between the bar and the box below.
struct SoftShadow<Outline: Shape>: View {
    var shape: Outline
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let strength = scheme == .dark ? 0.55 : 0.3
        ZStack {
            shape.fill(.black)
                .shadow(color: .black.opacity(strength), radius: 26, y: 16)
                .shadow(color: .black.opacity(strength * 0.4), radius: 4, y: 2)
            shape.fill(.black).blendMode(.destinationOut)
        }
        .compositingGroup()
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
