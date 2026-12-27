import AppKit

/// How the bar arrives. It moves the finished picture, not the controls inside, so
/// typing works from the first moment. Each style moves in its own way, so that no two
/// look alike.
enum Entrance: String, CaseIterable {
    case pop, drop, rise, flip, swing, unfold, fade, none

    var name: String {
        switch self {
        case .pop: "Pop"
        case .drop: "Drop In"
        case .rise: "Rise Up"
        case .flip: "Flip"
        case .swing: "Swing"
        case .unfold: "Unfold"
        case .fade: "Fade"
        case .none: "None"
        }
    }

    /// Seconds until it's completely still. It can be read, and typed in, well before that.
    var length: Double {
        switch self { case .pop: 0.7; case .drop: 0.85; case .rise: 0.75; case .flip: 1; case .swing: 1; case .unfold: 0.8; case .fade: 0.45; case .none: 0 }
    }

    /// 0 to 1, going past 1 and settling back. A lower `calm` wobbles for longer.
    static func spring(_ t: Double, calm: Double, speed: Double) -> Double {
        t <= 0 ? 0 : 1 - exp(-calm * t) * (cos(speed * t) + calm / speed * sin(speed * t))
    }

    /// The fixed point it moves around, from the middle of the bar: right, then down.
    private func pivot(_ bar: NSSize) -> (x: Double, y: Double) {
        switch self {
        case .drop, .rise: (0, bar.height / 2)
        case .flip: (0, -bar.height / 2)
        case .swing: (-bar.width / 2, -bar.height / 2)
        default: (0, 0)
        }
    }

    /// Its shape after so many seconds. `up` is 1 if larger numbers are higher on screen.
    private func pose(_ t: Double, up: Double) -> CATransform3D {
        func shape(_ x: Double, _ y: Double, lift: Double = 0) -> CATransform3D { CATransform3DScale(CATransform3DMakeTranslation(0, lift * up, 0), x, y, 1) }
        switch self {
        case .pop:
            // Bursts out of a dot, too big at first.
            let s = 0.12 + 0.88 * Self.spring(t, calm: 9, speed: 17)
            return shape(s, s)
        case .drop:
            // Falls, lands with a squash, and bounces twice.
            let fall = 0.25, landings = [(fall, 0.25, 58.0), (fall + 0.25, 0.14, 14.0)]
            var lift = t < fall ? 200 * (1 - pow(t / fall, 2)) : 0, squash = 0.0
            for (start, length, height) in landings where t >= start && t < start + length {
                let p = (t - start) / length
                lift = height * 4 * p * (1 - p)
            }
            for (at, amount) in [(fall, 0.42), (fall + 0.25, 0.2), (fall + 0.39, 0.08)] where t >= at { squash += amount * exp(-(t - at) * 20) }
            return shape((1 + squash * 0.12), 1 - squash, lift: lift)
        case .rise:
            // Shoots up from far below, stretched by its own speed.
            let s = Self.spring(t, calm: 8.5, speed: 11), before = Self.spring(t - 0.016, calm: 8.5, speed: 11), pull = min(1, abs(s - before) * 14)
            return shape(1 - 0.35 * pull, 1 + 1.1 * pull, lift: -430 * (1 - s))
        case .flip:
            // A flap hinged along its top edge, falling shut.
            var t3 = CATransform3DIdentity
            t3.m34 = -1 / 520
            return CATransform3DRotate(t3, 1.5 * (1 - Self.spring(t, calm: 5.2, speed: 14)) * up, 1, 0, 0)
        case .swing:
            // A sign hanging from its left corner.
            return CATransform3DMakeRotation(-0.42 * (1 - Self.spring(t, calm: 5.2, speed: 12.5)) * up, 0, 0, 1)
        case .unfold:
            // A thin line shoots out sideways, then opens up and down.
            let wide = 1 - pow(1 - min(1, t / 0.24), 3)
            return shape(0.02 + 0.98 * wide, 0.06 + 0.94 * Self.spring(t - 0.2, calm: 9, speed: 18))
        case .fade, .none: return CATransform3DIdentity
        }
    }

    /// Plays it on a window that has just been shown. `bar` is measured from the window's top left.
    @MainActor func play(_ window: NSWindow, bar: NSRect) {
        guard self != .none else { window.alphaValue = 1; return }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.alphaValue = 0
        NSAnimationContext.runAnimationGroup {
            $0.duration = self == .fade ? length : 0.06
            $0.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().alphaValue = 1
        }
        guard !calm, self != .fade, let layer = window.contentView?.layer else { return }
        // A layer moves by the rules of the one it sits in, which can be the other way up from its own.
        let flipped = layer.superlayer?.contentsAreFlipped() ?? false, pivot = pivot(bar.size)
        let px = bar.midX + pivot.x, py = bar.midY + pivot.y
        // Turn around the chosen point instead of the layer's own anchor.
        let x = px - layer.bounds.width * layer.anchorPoint.x
        let y = (flipped ? py : layer.bounds.height - py) - layer.bounds.height * layer.anchorPoint.y
        let steps = Int(length * 120)
        let move = CAKeyframeAnimation(keyPath: "transform")
        move.values = (0...steps).map { i in
            // The last trace of movement is eased out, so it never ends with a jump.
            let t = Double(i) / 120, left = max(0, (t / length - 0.8) / 0.2), pose = i == steps ? CATransform3DIdentity : Self.mix(pose(t, up: flipped ? -1 : 1), left)
            return NSValue(caTransform3D: CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-x, -y, 0), pose), CATransform3DMakeTranslation(x, y, 0)))
        }
        move.duration = length; move.calculationMode = .linear
        layer.add(move, forKey: "entrance")
    }

    /// Part of the way from a shape back to normal.
    static func mix(_ a: CATransform3D, _ p: Double) -> CATransform3D {
        guard p > 0 else { return a }
        var r = a; let i = CATransform3DIdentity
        for part in [\CATransform3D.m11, \.m12, \.m13, \.m14, \.m21, \.m22, \.m23, \.m24, \.m31, \.m32, \.m33, \.m34, \.m41, \.m42, \.m43, \.m44] { r[keyPath: part] += (i[keyPath: part] - r[keyPath: part]) * p }
        return r
    }

    /// Shrinks a window away, then hides it. For windows that don't have the keyboard.
    @MainActor static func leave(_ window: NSWindow) {
        (window as? PillPanel)?.pop?.cancel()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let layer = window.contentView?.layer else { window.orderOut(nil); return }
        window.ignoresMouseEvents = true
        let x = layer.bounds.width * (0.5 - layer.anchorPoint.x), y = layer.bounds.height * (0.5 - layer.anchorPoint.y)
        let away = CABasicAnimation(keyPath: "transform")
        away.toValue = NSValue(caTransform3D: CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-x, -y, 0), CATransform3DMakeScale(0.7, 0.7, 1)), CATransform3DMakeTranslation(x, y, 0)))
        away.duration = 0.16; away.timingFunction = CAMediaTimingFunction(name: .easeIn)
        away.fillMode = .forwards; away.isRemovedOnCompletion = false
        layer.add(away, forKey: "leaving")
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.16; window.animator().alphaValue = 0 }) { MainActor.assumeIsolated { window.orderOut(nil) } }
    }
}
