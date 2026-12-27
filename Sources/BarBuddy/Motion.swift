import SwiftUI

// Small movements shared around the app. All are short, and none hold up typing.

/// Buttons squash a little when pressed, then spring back.
struct SpringPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.88 : 1).brightness(configuration.isPressed ? 0.12 : 0)
            .animation(.spring(duration: 0.24, bounce: 0.5), value: configuration.isPressed)
    }
}

/// Text that rises into place one letter after another.
struct LetterReveal: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.textRenderer(Letters(progress: phase == .willAppear ? 0 : 1)).opacity(phase == .didDisappear ? 0 : 1)
    }

    private struct Letters: TextRenderer {
        var progress: Double
        var animatableData: Double { get { progress } set { progress = newValue } }

        func draw(layout: Text.Layout, in context: inout GraphicsContext) {
            let letters = layout.flatMap { $0 }.flatMap { $0 }
            guard progress < 1 else { letters.forEach { context.draw($0) }; return }
            for (i, letter) in letters.enumerated() {
                // The last letter starts a bit after halfway.
                let start = 0.55 * Double(i) / Double(max(1, letters.count)), p = min(1, max(0, (progress - start) / 0.45))
                var c = context
                c.opacity = p
                c.translateBy(x: 0, y: (1 - p) * 9)
                if p < 1 { c.addFilter(.blur(radius: (1 - p) * 4)) }
                c.draw(letter)
            }
        }
    }
}

/// A quick shake of the head when something can't be done yet.
struct Shake: ViewModifier {
    var count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, trigger: count) { $0.offset(x: reduceMotion ? 0 : $1) } keyframes: { _ in
            CubicKeyframe(-9, duration: 0.06); CubicKeyframe(8, duration: 0.08); CubicKeyframe(-5, duration: 0.08); CubicKeyframe(3, duration: 0.07); CubicKeyframe(0, duration: 0.07)
        }
    }
}

/// Rows of a list that slide in just after one another, once `isIn` turns on.
struct ArriveInTurn: ViewModifier {
    var place: Int
    var isIn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.opacity(isIn ? 1 : 0).offset(y: isIn || reduceMotion ? 0 : -9)
            .animation(.spring(duration: 0.22, bounce: 0.3).delay(0.022 * Double(place)), value: isIn)
    }
}
